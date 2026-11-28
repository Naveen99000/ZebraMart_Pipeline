import argparse
import csv
import hashlib
import io
import json
import os

from decimal import Decimal
from pathlib import Path
from uuid import UUID

import yaml

from psycopg.rows import dict_row
from psycopg.types.json import set_json_loads

from postgres_connection import get_postgres_connection


ROOT = Path(__file__).resolve().parent.parent

OUTPUT_ROOT = ROOT / "data" / "postgres_cdc"

LOCK_NAMESPACE = 391
LOCK_ID = 2


# ============================================
# 1. LOAD ENTITY CONFIGURATION
# ============================================

def load_entities():

    config_path = ROOT / "config" / "entities.yaml"

    with config_path.open("r", encoding="utf-8") as file:

        return yaml.safe_load(file)["entities"]


# ============================================
# 2. ACQUIRE TRANSACTION LOCK
# ============================================

def acquire_lock(cursor):

    cursor.execute(
        """
        SELECT pg_try_advisory_xact_lock(
            %s, %s
        ) AS acquired;
        """,
        (LOCK_NAMESPACE, LOCK_ID),
    )

    if not cursor.fetchone()["acquired"]:

        raise RuntimeError(
            "Another extraction worker is active."
        )


# ============================================
# 3. RETRIEVE REGISTERED BATCH
# ============================================

def get_batch(cursor, batch_id):

    cursor.execute(
        """
        SELECT
            extraction_batch_id,
            entity_name,
            batch_status,
            event_count,
            file_name,
            file_checksum
        FROM control.extraction_batches
        WHERE extraction_batch_id = %s;
        """,
        (batch_id,),
    )

    batch = cursor.fetchone()

    if not batch:

        raise RuntimeError(
            "Extraction batch does not exist."
        )

    if batch["batch_status"] not in (
        "CREATED",
        "EXTRACTED",
    ):

        raise RuntimeError(
            "CSV generation is not permitted for "
            f"status {batch['batch_status']}."
        )

    return batch


# ============================================
# 4. RETRIEVE ASSIGNED CDC EVENTS
# ============================================

def get_batch_events(cursor, batch_id):

    cursor.execute(
        """
        SELECT
            e.event_id,
            e.entity_name,
            e.business_key,
            e.operation,
            e.source_version,
            e.new_payload
        FROM control.extraction_batch_events be

        JOIN cdc.change_events e
            ON be.event_id = e.event_id

        WHERE be.extraction_batch_id = %s

        ORDER BY e.event_id;
        """,
        (batch_id,),
    )

    return cursor.fetchall()


# ============================================
# 5. NORMALIZE CSV VALUES
# ============================================

def normalize_value(value):

    if value is None:
        return ""

    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"

    if isinstance(value, Decimal):
        return format(value, "f")

    if isinstance(value, (dict, list)):

        raise RuntimeError(
            "Unexpected nested JSON value."
        )

    return str(value)


# ============================================
# 6. TRANSFORM CDC EVENTS INTO CSV ROWS
# ============================================

def build_rows(batch, events, entity_config):

    columns = entity_config["columns"]

    business_key_column = (
        entity_config["business_key"].lower()
    )

    if len(events) != batch["event_count"]:

        raise RuntimeError(
            "Assigned event count mismatch."
        )

    if not events:

        raise RuntimeError(
            "Batch contains no events."
        )

    rows = []
    seen_keys = set()

    for event in events:

        if event["entity_name"] != batch["entity_name"]:

            raise RuntimeError(
                "Unexpected entity in batch."
            )

        if event["operation"] not in (
            "INSERT",
            "UPDATE",
        ):

            raise RuntimeError(
                "Unsupported CDC operation."
            )

        if event["source_version"] <= 0:

            raise RuntimeError(
                "Invalid source version."
            )

        payload = event["new_payload"]

        if not isinstance(payload, dict):

            raise RuntimeError(
                "Invalid CDC payload."
            )

        business_key = payload.get(
            business_key_column
        )

        if not business_key:

            raise RuntimeError(
                "Missing business key."
            )

        if business_key != event["business_key"]:

            raise RuntimeError(
                "CDC business key mismatch."
            )

        if business_key in seen_keys:

            raise RuntimeError(
                "Duplicate business key in batch."
            )

        seen_keys.add(business_key)

        row = []

        for column in columns:

            if column == "SOURCE_VERSION":

                value = event["source_version"]

            else:

                payload_key = column.lower()

                if payload_key not in payload:

                    raise RuntimeError(
                        f"Missing payload field: "
                        f"{payload_key}"
                    )

                value = payload[payload_key]

            row.append(normalize_value(value))

        rows.append(row)

    return columns, rows


# ============================================
# 7. GENERATE DETERMINISTIC CSV CONTENT
# ============================================

def build_csv_content(columns, rows):

    buffer = io.StringIO(newline="")

    writer = csv.writer(
        buffer,
        lineterminator="\r\n",
        quoting=csv.QUOTE_MINIMAL,
    )

    writer.writerow(columns)
    writer.writerows(rows)

    return buffer.getvalue().encode("utf-8")


# ============================================
# 8. CALCULATE SHA-256 CHECKSUM
# ============================================

def calculate_checksum(content):

    return hashlib.sha256(content).hexdigest()


# ============================================
# 9. VALIDATE GENERATED CSV
# ============================================

def validate_csv(content, columns, expected_rows):

    buffer = io.StringIO(
        content.decode("utf-8"),
        newline="",
    )

    reader = csv.reader(buffer, strict=True)

    header = next(reader)

    if header != columns:

        raise RuntimeError(
            "CSV header mismatch."
        )

    actual_count = 0

    for row in reader:

        if len(row) != len(columns):

            raise RuntimeError(
                "CSV column count mismatch."
            )

        actual_count += 1

    if actual_count != expected_rows:

        raise RuntimeError(
            "CSV record count mismatch."
        )


# ============================================
# 10. WRITE FILE SAFELY
# ============================================

def write_csv_file(path, content):

    path.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    if path.exists():

        existing_content = path.read_bytes()

        if existing_content != content:

            raise RuntimeError(
                "Existing CSV content differs. "
                "Automatic overwrite refused."
            )

        print("File action     : REUSED_EXISTING")

        return

    temp_path = path.with_suffix(".csv.tmp")

    try:

        with temp_path.open("wb") as file:

            file.write(content)
            file.flush()

            os.fsync(file.fileno())

        os.replace(temp_path, path)

    finally:

        if temp_path.exists():

            temp_path.unlink()

    print("File action     : CREATED")


# ============================================
# 11. UPDATE EXTRACTION BATCH
# ============================================

def update_batch(
    cursor,
    batch_id,
    relative_path,
    checksum,
):

    cursor.execute(
        """
        UPDATE control.extraction_batches

        SET
            batch_status = 'EXTRACTED',
            file_name = %s,
            file_checksum = %s,
            extracted_at = COALESCE(
                extracted_at,
                clock_timestamp()
            ),
            error_message = NULL

        WHERE extraction_batch_id = %s

        AND batch_status IN (
            'CREATED',
            'EXTRACTED'
        );
        """,
        (
            relative_path,
            checksum,
            batch_id,
        ),
    )

    if cursor.rowcount != 1:

        raise RuntimeError(
            "Batch status update failed."
        )


# ============================================
# 12. MAIN CSV GENERATION ENGINE
# ============================================

def main():

    parser = argparse.ArgumentParser(
        description="ZebraMart CDC CSV generator"
    )

    parser.add_argument(
        "--batch-id",
        required=True,
        type=UUID,
    )

    parser.add_argument(
        "--dry-run",
        action="store_true",
    )

    args = parser.parse_args()

    entities = load_entities()

    print("=" * 65)
    print("ZEBRAMART - POSTGRESQL CDC CSV GENERATOR")
    print("=" * 65)

    with get_postgres_connection() as connection:

        # Preserve numeric precision in JSONB payloads.
        set_json_loads(
            lambda value: json.loads(
                value,
                parse_float=Decimal,
            ),
            connection,
        )

        with connection.cursor(
            row_factory=dict_row
        ) as cursor:

            acquire_lock(cursor)

            batch = get_batch(
                cursor,
                args.batch_id,
            )

            entity = batch["entity_name"]

            if entity not in entities:

                raise RuntimeError(
                    "Unknown entity configuration."
                )

            events = get_batch_events(
                cursor,
                args.batch_id,
            )

            columns, rows = build_rows(
                batch,
                events,
                entities[entity],
            )

            content = build_csv_content(
                columns,
                rows,
            )

            validate_csv(
                content,
                columns,
                batch["event_count"],
            )

            checksum = calculate_checksum(content)

            file_name = (
                f"{entity.lower()}_delta_pg_"
                f"{args.batch_id.hex}.csv"
            )

            output_path = (
                OUTPUT_ROOT
                / entity.lower()
                / file_name
            )

            relative_path = (
                output_path
                .relative_to(ROOT)
                .as_posix()
            )

            if batch["batch_status"] == "EXTRACTED":

                if batch["file_name"] != relative_path:

                    raise RuntimeError(
                        "Registered filename mismatch."
                    )

                if batch["file_checksum"] != checksum:

                    raise RuntimeError(
                        "Registered checksum mismatch."
                    )

            print(f"Batch ID        : {args.batch_id}")
            print(f"Entity          : {entity}")
            print(f"Current status  : {batch['batch_status']}")
            print(f"CSV records     : {len(rows)}")
            print(f"CSV columns     : {len(columns)}")
            print(f"File size       : {len(content)} bytes")
            print(f"SHA-256         : {checksum}")
            print(f"Output file     : {relative_path}")

            if args.dry_run:

                print("\nDRY RUN SUCCESSFUL")
                print("No file or database changes.")
                return

            write_csv_file(
                output_path,
                content,
            )

            if calculate_checksum(
                output_path.read_bytes()
            ) != checksum:

                raise RuntimeError(
                    "Written file checksum mismatch."
                )

            update_batch(
                cursor,
                args.batch_id,
                relative_path,
                checksum,
            )

    print("\nCSV GENERATION SUCCESSFUL")
    print("Batch status    : EXTRACTED")
    print("Acknowledged    : 0")


if __name__ == "__main__":
    main()