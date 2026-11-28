import argparse
import hashlib
import json

from decimal import Decimal
from pathlib import Path
from uuid import UUID

import yaml

from psycopg.rows import dict_row
from psycopg.types.json import set_json_loads

from postgres_connection import get_postgres_connection
from snowflake_connection import get_snowflake_connection


ROOT = Path(__file__).resolve().parent.parent

LOCK_NAMESPACE = 391
LOCK_ID = 2


# ============================================
# 1. LOAD CONFIGURATION
# ============================================

def load_entities():

    with (ROOT / "config" / "entities.yaml").open(
        "r", encoding="utf-8"
    ) as file:

        return yaml.safe_load(file)["entities"]


# ============================================
# 2. VALIDATION HELPER
# ============================================

def require(condition, message):

    if not condition:
        raise RuntimeError(message)


# ============================================
# 3. ACQUIRE POSTGRESQL LOCK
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

    require(
        cursor.fetchone()["acquired"],
        "Another extraction worker is active.",
    )


# ============================================
# 4. RETRIEVE POSTGRESQL BATCH
# ============================================

def get_batch(cursor, batch_id):

    cursor.execute(
        """
        SELECT *
        FROM control.extraction_batches
        WHERE extraction_batch_id = %s
        FOR UPDATE;
        """,
        (batch_id,),
    )

    batch = cursor.fetchone()

    require(
        batch is not None,
        "Extraction batch not found.",
    )

    return batch


# ============================================
# 5. RETRIEVE ASSIGNED EVENTS
# ============================================

def get_events(cursor, batch):

    cursor.execute(
        """
        SELECT
            e.event_id,
            e.entity_name,
            e.business_key,
            e.source_version,
            e.new_payload,
            a.extraction_batch_id
                AS acknowledged_batch_id

        FROM control.extraction_batch_events be

        JOIN cdc.change_events e
            ON be.event_id = e.event_id

        LEFT JOIN control.event_acknowledgements a
            ON e.event_id = a.event_id

        WHERE be.extraction_batch_id = %s

        ORDER BY e.event_id;
        """,
        (batch["extraction_batch_id"],),
    )

    events = cursor.fetchall()

    require(
        len(events) == batch["event_count"],
        "Assigned event count mismatch.",
    )

    require(
        len({
            event["business_key"]
            for event in events
        }) == len(events),
        "Duplicate business keys detected.",
    )

    for event in events:

        require(
            event["entity_name"]
            == batch["entity_name"],
            "Unexpected entity in batch.",
        )

    return events


# ============================================
# 6. VERIFY LOCAL CSV CHECKSUM
# ============================================

def verify_local_file(batch):

    require(
        batch["file_name"]
        and batch["file_checksum"],
        "Missing file metadata.",
    )

    path = (
        ROOT / batch["file_name"]
    ).resolve()

    require(
        path.is_relative_to(
            ROOT / "data" / "postgres_cdc"
        ),
        "Unexpected CSV file location.",
    )

    require(
        path.is_file(),
        "Registered CSV file does not exist.",
    )

    checksum = hashlib.sha256(
        path.read_bytes()
    ).hexdigest()

    require(
        checksum.lower()
        == batch["file_checksum"].lower(),
        "Local CSV checksum mismatch.",
    )

    return path


# ============================================
# 7. SNOWFLAKE QUERY HELPER
# ============================================

def fetch_dicts(cursor, query, params=None):

    cursor.execute(
        query,
        params or (),
    )

    columns = [
        column[0].upper()
        for column in cursor.description
    ]

    return [
        dict(zip(columns, row))
        for row in cursor.fetchall()
    ]


# ============================================
# ============================================
# 8A. VERIFY SNOWPIPE MANIFEST
# ============================================

def verify_manifest(batch, entity_config, path):

    stage_file = (
        entity_config["stage_directory"]
        + "/"
        + path.name
    )

    manifest_directory = ROOT / "manifests"

    matches = []

    for manifest_path in manifest_directory.glob("*.json"):

        with manifest_path.open(
            "r", encoding="utf-8"
        ) as file:

            manifest = json.load(file)

        if manifest.get("file_name") == stage_file:

            matches.append(manifest)

    require(
        len(matches) == 1,
        "Expected exactly one matching manifest."
    )

    manifest = matches[0]

    require(
        manifest.get("entity") == batch["entity_name"],
        "Manifest entity mismatch."
    )

    require(
        manifest.get("channel") == "INTERNAL_REST",
        "Unexpected ingestion channel."
    )

    expected_pipe = (
        "ZEBRA_DB.RAW."
        + entity_config["pipe"]
    )

    require(
        manifest.get("pipe") == expected_pipe,
        "Manifest pipe mismatch."
    )

    require(
        manifest.get("status") == "PROCESSED",
        "Manifest processing is incomplete."
    )

    require(
        manifest.get("batch_status") == "SUCCESS",
        "Manifest batch is not successful."
    )

    require(
        manifest.get("local_sha256", "").lower()
        == batch["file_checksum"].lower(),
        "Manifest local SHA-256 mismatch."
    )

    require(
        manifest.get("local_size_bytes")
        == path.stat().st_size,
        "Manifest local file size mismatch."
    )

    require(
        manifest.get("expected_records")
        == batch["event_count"],
        "Manifest expected record count mismatch."
    )

    require(
        manifest.get("landed_records")
        == batch["event_count"],
        "Manifest landed record count mismatch."
    )

    require(
        manifest.get("pass_records")
        == batch["event_count"],
        "Manifest PASS record count mismatch."
    )

    require(
        manifest.get("quarantine_records") == 0,
        "Manifest contains quarantined records."
    )

    required_fields = [
        "batch_id",
        "stage_checksum",
        "content_key",
        "stage_size_bytes",
    ]

    for field in required_fields:

        require(
            bool(manifest.get(field)),
            f"Missing manifest metadata: {field}"
        )

    print("Manifest         : VERIFIED")

    return manifest


# ============================================
# 8B. VERIFY FILE INGESTION REGISTRY
# ============================================

def verify_registry(
    cursor,
    batch,
    entity_config,
    path,
):

    manifest = verify_manifest(
        batch,
        entity_config,
        path,
    )

    rows = fetch_dicts(
        cursor,
        """
        SELECT
            BATCH_ID,
            SOURCE_TABLE,
            SOURCE_FILE_NAME,
            SOURCE_FILE_CHECKSUM,
            FILE_SIZE_BYTES,
            INGESTION_STATUS,
            ROWS_LOADED,
            SOURCE_FILE_CONTENT_KEY

        FROM ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY

        WHERE SOURCE_TABLE = %s
        AND SOURCE_FILE_NAME = %s;
        """,
        (
            batch["entity_name"],
            manifest["file_name"],
        ),
    )

    require(
        len(rows) == 1,
        "Expected exactly one ingestion registry row."
    )

    registry = rows[0]

    require(
        registry["INGESTION_STATUS"] == "SUCCESS",
        "Snowflake ingestion is not successful."
    )

    require(
        str(registry["BATCH_ID"])
        == str(manifest["batch_id"]),
        "Manifest and registry batch ID mismatch."
    )

    require(
        registry["SOURCE_FILE_CHECKSUM"]
        and registry["SOURCE_FILE_CHECKSUM"].lower()
        == manifest["stage_checksum"].lower(),
        "Snowflake stage checksum mismatch."
    )

    require(
        registry["FILE_SIZE_BYTES"]
        == manifest["stage_size_bytes"],
        "Snowflake stage file size mismatch."
    )

    require(
        registry["SOURCE_FILE_CONTENT_KEY"]
        == manifest["content_key"],
        "Snowflake content key mismatch."
    )

    require(
        registry["ROWS_LOADED"]
        == batch["event_count"],
        "Snowflake loaded row count mismatch."
    )

    if batch["snowflake_batch_id"]:

        require(
            str(registry["BATCH_ID"])
            == str(batch["snowflake_batch_id"]),
            "Snowflake batch ID mismatch."
        )

    print("Stage checksum   : VERIFIED")
    print("Stage file size  : VERIFIED")
    print("Content key      : VERIFIED")

    return registry

# ============================================
# 9. VERIFY SNOWFLAKE PROCESSING AUDIT
# ============================================

def verify_audit(cursor, batch, snowflake_batch_id):

    rows = fetch_dicts(
        cursor,
        """
        SELECT
            BATCH_ID,
            BATCH_STATUS,
            SOURCE_RECORD_COUNT,
            PASS_RECORD_COUNT,
            QUARANTINE_RECORD_COUNT,

            COALESCE(
                PROCESSING_REJECTION_COUNT, 0
            ) AS PROCESSING_REJECTION_COUNT,

            COALESCE(
                REPLAY_RECORD_COUNT, 0
            ) AS REPLAY_RECORD_COUNT,

            COALESCE(
                STALE_RECORD_COUNT, 0
            ) AS STALE_RECORD_COUNT,

            COALESCE(
                VERSION_CONFLICT_COUNT, 0
            ) AS VERSION_CONFLICT_COUNT,

            INSERTED_RECORD_COUNT,
            UPDATED_RECORD_COUNT,
            CIRCUIT_BREAKER_STATUS,
            COMPLETED_AT

        FROM ZEBRA_DB.CONTROL.PIPELINE_BATCH_AUDIT

        WHERE BATCH_ID = %s;
        """,
        (snowflake_batch_id,),
    )

    require(
        len(rows) == 1,
        "Expected exactly one pipeline audit row.",
    )

    audit = rows[0]

    require(
        audit["BATCH_STATUS"] == "SUCCESS",
        "Snowflake processing is not successful.",
    )

    require(
        audit["SOURCE_RECORD_COUNT"]
        == batch["event_count"],
        "Audit source record count mismatch.",
    )

    require(
        audit["PASS_RECORD_COUNT"]
        == batch["event_count"],
        "Not all source records passed validation.",
    )

    zero_fields = [
        "QUARANTINE_RECORD_COUNT",
        "PROCESSING_REJECTION_COUNT",
        "REPLAY_RECORD_COUNT",
        "STALE_RECORD_COUNT",
        "VERSION_CONFLICT_COUNT",
    ]

    for field in zero_fields:

        require(
            audit[field] == 0,
            f"Unexpected audit value: "
            f"{field}={audit[field]}",
        )

    require(
        audit["CIRCUIT_BREAKER_STATUS"]
        == "ALLOWED",
        "Circuit breaker did not allow processing.",
    )

    require(
        audit["COMPLETED_AT"] is not None,
        "Missing audit completion timestamp.",
    )

    return audit


# ============================================
# 10. NORMALIZE VALUES FOR COMPARISON
# ============================================

def normalize(value, column):

    if value is None:
        return None

    if column == "PRICE_AMOUNT":

        return Decimal(str(value))

    if column == "IS_CURRENT":

        if isinstance(value, bool):
            return value

        text = str(value).upper()

        require(
            text in ("TRUE", "FALSE"),
            "Invalid boolean value.",
        )

        return text == "TRUE"

    if column == "SOURCE_VERSION":

        return int(value)

    return str(value)


# ============================================
# 11. VERIFY CURATED BUSINESS RECORDS
# ============================================

def verify_curated(
    cursor,
    batch,
    events,
    entity_config,
    snowflake_batch_id,
):

    entity = batch["entity_name"]

    key = entity_config["business_key"]

    columns = [
        column
        for column in entity_config["columns"]
        if column != "SOURCE_VERSION"
    ]

    column_sql = ", ".join(columns)

    rows = fetch_dicts(
        cursor,
        f"""
        SELECT
            {column_sql},
            LAST_SOURCE_VERSION,
            LAST_BATCH_ID,
            IS_VALID

        FROM ZEBRA_DB.CURATED.{entity}

        WHERE LAST_BATCH_ID = %s;
        """,
        (snowflake_batch_id,),
    )

    require(
        len(rows) == len(events),
        "CURATED batch record count mismatch.",
    )

    target = {
        row[key]: row
        for row in rows
    }

    require(
        len(target) == len(rows),
        "Duplicate CURATED business keys.",
    )

    for event in events:

        business_key = event["business_key"]

        require(
            business_key in target,
            f"Missing CURATED key: {business_key}",
        )

        row = target[business_key]

        require(
            row["IS_VALID"] is True,
            f"Invalid CURATED record: {business_key}",
        )

        require(
            row["LAST_SOURCE_VERSION"]
            == event["source_version"],
            f"Source version mismatch: {business_key}",
        )

        payload = event["new_payload"]

        for column in columns:

            expected = normalize(
                payload[column.lower()],
                column,
            )

            actual = normalize(
                row[column],
                column,
            )

            require(
                expected == actual,
                f"CURATED attribute mismatch: "
                f"{business_key}, {column}",
            )

    return len(rows)


# ============================================
# 12. VERIFY CUSTOMER SCD2 HISTORY
# ============================================

def verify_customer_history(
    cursor,
    events,
):

    columns = [
        "CUSTOMER_ID",
        "FIRST_NAME",
        "LAST_NAME",
        "EMAIL",
        "MOBILE",
        "CITY",
    ]

    for event in events:

        rows = fetch_dicts(
            cursor,
            """
            SELECT
                CUSTOMER_ID,
                FIRST_NAME,
                LAST_NAME,
                EMAIL,
                MOBILE,
                CITY,
                SOURCE_VERSION,
                IS_VALID,
                EFFECTIVE_TO

            FROM ZEBRA_DB.CURATED.DIM_CUSTOMER_HISTORY

            WHERE CUSTOMER_ID = %s
            AND IS_CURRENT = TRUE;
            """,
            (event["business_key"],),
        )

        require(
            len(rows) == 1,
            "Expected exactly one current "
            "customer history record.",
        )

        row = rows[0]

        require(
            row["IS_VALID"] is True,
            "Invalid current history record.",
        )

        require(
            row["EFFECTIVE_TO"] is None,
            "Current history has an end timestamp.",
        )

        require(
            row["SOURCE_VERSION"]
            <= event["source_version"],
            "Unexpected history source version.",
        )

        for column in columns:

            require(
                row[column]
                == event["new_payload"][column.lower()],
                f"Customer history mismatch: "
                f"{event['business_key']}, {column}",
            )

    return len(events)


# ============================================
# 13. ACKNOWLEDGE POSTGRESQL EVENTS
# ============================================

def acknowledge(
    cursor,
    batch,
    events,
    registry,
    audit,
):

    batch_id = batch["extraction_batch_id"]

    require(
        all(
            event["acknowledged_batch_id"] is None
            for event in events
        ),
        "Unexpected existing acknowledgement.",
    )

    cursor.executemany(
        """
        INSERT INTO control.event_acknowledgements (
            event_id,
            extraction_batch_id
        )
        VALUES (%s, %s);
        """,
        [
            (event["event_id"], batch_id)
            for event in events
        ],
    )

    cursor.execute(
        """
        SELECT COUNT(*) AS acknowledged

        FROM control.event_acknowledgements

        WHERE extraction_batch_id = %s;
        """,
        (batch_id,),
    )

    acknowledged = cursor.fetchone()["acknowledged"]

    require(
        acknowledged == batch["event_count"],
        "Acknowledgement count mismatch.",
    )

    cursor.execute(
        """
        UPDATE control.extraction_batches

        SET
            batch_status = 'SUCCESS',
            snowflake_batch_id = %s,
            pass_record_count = %s,
            quarantine_record_count = %s,
            submitted_at = COALESCE(
                submitted_at,
                clock_timestamp()
            ),
            completed_at = clock_timestamp(),
            error_message = NULL

        WHERE extraction_batch_id = %s

        AND batch_status IN (
            'EXTRACTED',
            'SUBMITTED'
        );
        """,
        (
            str(registry["BATCH_ID"]),
            audit["PASS_RECORD_COUNT"],
            audit["QUARANTINE_RECORD_COUNT"],
            batch_id,
        ),
    )

    require(
        cursor.rowcount == 1,
        "Batch completion update failed.",
    )

    return acknowledged


# ============================================
# 14. MAIN RECONCILIATION ENGINE
# ============================================

def main():

    parser = argparse.ArgumentParser(
        description="ZebraMart CDC reconciliation"
    )

    parser.add_argument(
        "--batch-id",
        required=True,
        type=UUID,
    )

    mode = parser.add_mutually_exclusive_group(
        required=True
    )

    mode.add_argument(
        "--dry-run",
        action="store_true",
    )

    mode.add_argument(
        "--acknowledge",
        action="store_true",
    )

    args = parser.parse_args()

    entities = load_entities()

    print("=" * 65)
    print("ZEBRAMART - CDC BATCH RECONCILIATION")
    print("=" * 65)

    with get_postgres_connection() as pg:

        set_json_loads(
            lambda value: json.loads(
                value,
                parse_float=Decimal,
            ),
            pg,
        )

        with pg.cursor(
            row_factory=dict_row
        ) as pg_cursor:

            acquire_lock(pg_cursor)

            batch = get_batch(
                pg_cursor,
                args.batch_id,
            )

            events = get_events(
                pg_cursor,
                batch,
            )

            if batch["batch_status"] == "SUCCESS":

                require(
                    all(
                        event["acknowledged_batch_id"]
                        == args.batch_id
                        for event in events
                    ),
                    "Successful batch has "
                    "inconsistent acknowledgements.",
                )

                print("BATCH ALREADY ACKNOWLEDGED")
                print(f"Batch ID : {args.batch_id}")
                print(f"Events   : {len(events)}")

                return

            require(
                batch["batch_status"] in (
                    "EXTRACTED",
                    "SUBMITTED",
                ),
                "Batch is not ready for reconciliation.",
            )

            require(
                all(
                    event["acknowledged_batch_id"] is None
                    for event in events
                ),
                "Batch has unexpected acknowledgements.",
            )

            entity = batch["entity_name"]

            require(
                entity in entities,
                "Unknown entity.",
            )

            entity_config = entities[entity]

            path = verify_local_file(batch)

            print(f"PostgreSQL batch : {args.batch_id}")
            print(f"Entity           : {entity}")
            print(f"Expected events  : {len(events)}")
            print("Local checksum   : VERIFIED")

            with get_snowflake_connection() as sf:

                with sf.cursor() as sf_cursor:

                    registry = verify_registry(
                        sf_cursor,
                        batch,
                        entity_config,
                        path,
                    )

                    snowflake_batch_id = registry["BATCH_ID"]

                    print(
                        "Snowflake batch  :",
                        snowflake_batch_id,
                    )

                    print("File registry    : VERIFIED")

                    audit = verify_audit(
                        sf_cursor,
                        batch,
                        snowflake_batch_id,
                    )

                    print("Pipeline audit   : VERIFIED")

                    verified = verify_curated(
                        sf_cursor,
                        batch,
                        events,
                        entity_config,
                        snowflake_batch_id,
                    )

                    print(
                        "CURATED records  :",
                        verified,
                    )

                    if entity == "CUSTOMERS":

                        history = verify_customer_history(
                            sf_cursor,
                            events,
                        )

                        print(
                            "SCD2 records     :",
                            history,
                        )

                    else:

                        print(
                            "SCD2 verification: "
                            "NOT IMPLEMENTED FOR ENTITY"
                        )

            print(
                "PASS records     :",
                audit["PASS_RECORD_COUNT"],
            )

            print(
                "Quarantine       :",
                audit["QUARANTINE_RECORD_COUNT"],
            )

            if args.dry_run:

                print("\nRECONCILIATION SUCCESSFUL")
                print("No events acknowledged.")

                return

            acknowledged = acknowledge(
                pg_cursor,
                batch,
                events,
                registry,
                audit,
            )

    print("\nACKNOWLEDGEMENT SUCCESSFUL")
    print("Batch status     : SUCCESS")
    print(f"Acknowledged     : {acknowledged}")


if __name__ == "__main__":
    main()