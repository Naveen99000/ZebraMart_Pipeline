import argparse
import hashlib
import subprocess
import sys
import time

from pathlib import Path

import yaml

from psycopg.rows import dict_row

from postgres_connection import get_postgres_connection


ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"

# Separate lock from the extraction transaction lock.
WRAPPER_LOCK_NAMESPACE = 391
WRAPPER_LOCK_ID = 6

DEFAULT_BATCH_SIZE = 1000
MAX_BATCH_SIZE = 10000


# ============================================
# 1. LOAD ENTITY CONFIGURATION
# ============================================

def load_entities():

    config_path = ROOT / "config" / "entities.yaml"

    with config_path.open(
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
# 3. ACQUIRE WRAPPER SESSION LOCK
# ============================================

def acquire_wrapper_lock(connection):

    with connection.cursor() as cursor:

        cursor.execute(
            """
            SELECT pg_try_advisory_lock(%s, %s);
            """,
            (
                WRAPPER_LOCK_NAMESPACE,
                WRAPPER_LOCK_ID,
            ),
        )

        acquired = cursor.fetchone()[0]

        require(
            acquired,
            "Another pipeline wrapper is running.",
        )


# ============================================
# 4. RELEASE WRAPPER SESSION LOCK
# ============================================

def release_wrapper_lock(connection):

    with connection.cursor() as cursor:

        cursor.execute(
            """
            SELECT pg_advisory_unlock(%s, %s);
            """,
            (
                WRAPPER_LOCK_NAMESPACE,
                WRAPPER_LOCK_ID,
            ),
        )


# ============================================
# 5. EXECUTE EXISTING PYTHON SCRIPTS
# ============================================

def run_script(script_name, arguments):

    script_path = SCRIPTS / script_name

    require(
        script_path.is_file(),
        f"Script not found: {script_name}",
    )

    command = [
        sys.executable,
        str(script_path),
        *arguments,
    ]

    print("\n" + "=" * 65, flush=True)

    print(
        f"EXECUTING: {script_name}",
        flush=True,
    )

    print("=" * 65, flush=True)

    result = subprocess.run(
        command,
        cwd=ROOT,
        check=False,
    )

    require(
        result.returncode == 0,
        f"{script_name} failed with "
        f"exit code {result.returncode}.",
    )


# ============================================
# 6. FIND UNFINISHED EXTRACTION BATCH
# ============================================

def find_unfinished_batch():

    with get_postgres_connection() as connection:

        with connection.cursor(
            row_factory=dict_row
        ) as cursor:

            cursor.execute(
                """
                SELECT *
                FROM control.extraction_batches

                WHERE batch_status <> 'SUCCESS'

                ORDER BY created_at;
                """
            )

            batches = cursor.fetchall()

    require(
        len(batches) <= 1,
        "Multiple unfinished batches detected.",
    )

    return batches[0] if batches else None


# ============================================
# 7. GET BATCH DETAILS
# ============================================

def get_batch(batch_id):

    with get_postgres_connection() as connection:

        with connection.cursor(
            row_factory=dict_row
        ) as cursor:

            cursor.execute(
                """
                SELECT *
                FROM control.extraction_batches

                WHERE extraction_batch_id = %s;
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
# 8. GET ENTITY EXTRACTION STATUS
# ============================================

def get_entity_status(entity):

    with get_postgres_connection() as connection:

        with connection.cursor(
            row_factory=dict_row
        ) as cursor:

            cursor.execute(
                """
                SELECT *
                FROM control.entity_extraction_status_vw

                WHERE entity_name = %s;
                """,
                (entity,),
            )

            status = cursor.fetchone()

    require(
        status is not None,
        f"Unknown entity: {entity}",
    )

    return status


# ============================================
# 9. COUNT ELIGIBLE EVENTS
# ============================================

def count_candidates(entity):

    with get_postgres_connection() as connection:

        with connection.cursor() as cursor:

            cursor.execute(
                """
                SELECT COUNT(*)

                FROM control.extraction_candidates_vw

                WHERE entity_name = %s;
                """,
                (entity,),
            )

            return cursor.fetchone()[0]


# ============================================
# 10. VERIFY DEPENDENCIES
# ============================================

def check_dependencies(entity, entities):

    dependencies = entities[entity].get(
        "dependencies", []
    )

    for parent in dependencies:

        status = get_entity_status(parent)

        require(
            status["pending_events"] == 0,
            f"{entity} blocked by {parent}: "
            f"{status['pending_events']} pending events.",
        )


# ============================================
# 11. REGISTER OR RECOVER BATCH
# ============================================

def register_or_recover_batch(
    entity,
    entities,
    batch_size,
):

    existing = find_unfinished_batch()

    if existing:

        require(
            existing["entity_name"] == entity,
            "Another entity has an unfinished batch: "
            f"{existing['entity_name']}",
        )

        require(
            existing["batch_status"] in (
                "CREATED",
                "EXTRACTED",
                "SUBMITTED",
            ),
            "Batch requires manual recovery: "
            f"{existing['batch_status']}",
        )

        print("\nRECOVERING EXISTING BATCH")

        print(
            "Batch ID:",
            existing["extraction_batch_id"],
        )

        print(
            "Status:",
            existing["batch_status"],
        )

        return existing

    check_dependencies(entity, entities)

    candidates = count_candidates(entity)

    if candidates == 0:

        status = get_entity_status(entity)

        require(
            status["pending_events"] == 0,
            "Pending events exist but no candidates "
            "are available.",
        )

        print(f"\n{entity}: NO PENDING EVENTS")

        return None

    run_script(
        "extract_postgres_cdc.py",
        [
            "--entity", entity,
            "--batch-size", str(batch_size),
            "--register",
        ],
    )

    batch = find_unfinished_batch()

    require(
        batch is not None,
        "Extraction did not register a batch.",
    )

    require(
        batch["entity_name"] == entity,
        "Registered entity mismatch.",
    )

    return batch


# ============================================
# 12. VERIFY REGISTERED CSV
# ============================================

def verify_csv(batch):

    require(
        batch["file_name"]
        and batch["file_checksum"],
        "Missing CSV metadata.",
    )

    path = (
        ROOT / batch["file_name"]
    ).resolve()

    require(
        path.is_relative_to(
            (ROOT / "data" / "postgres_cdc").resolve()
        ),
        "Unexpected CSV location.",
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
        "CSV checksum mismatch.",
    )

    print("Registered CSV checksum: VERIFIED")

    return path


# ============================================
# 13. VERIFY FINAL ACKNOWLEDGEMENTS
# ============================================

def verify_completion(batch_id):

    with get_postgres_connection() as connection:

        with connection.cursor(
            row_factory=dict_row
        ) as cursor:

            cursor.execute(
                """
                SELECT *

                FROM control.extraction_batch_status_vw

                WHERE extraction_batch_id = %s;
                """,
                (batch_id,),
            )

            batch = cursor.fetchone()

    require(
        batch is not None,
        "Completed batch not found.",
    )

    require(
        batch["batch_status"] == "SUCCESS",
        "Extraction batch is not successful.",
    )

    require(
        batch["expected_events"]
        == batch["assigned_events"]
        == batch["acknowledged_events"]
        == batch["pass_record_count"],
        "Final event reconciliation mismatch.",
    )

    require(
        batch["quarantine_record_count"] == 0,
        "Unexpected quarantined records.",
    )

    require(
        bool(batch["snowflake_batch_id"]),
        "Missing Snowflake batch ID.",
    )

    return batch


# ============================================
# 14. PROCESS ONE EXTRACTION BATCH
# ============================================

def process_entity(
    entity,
    entities,
    batch_size,
):

    started = time.perf_counter()

    print("\n" + "#" * 65, flush=True)

    print(
        f"PROCESSING ENTITY: {entity}",
        flush=True,
    )

    print("#" * 65, flush=True)

    batch = register_or_recover_batch(
        entity,
        entities,
        batch_size,
    )

    if batch is None:
        return 0

    batch_id = batch["extraction_batch_id"]

    # Generate or safely reuse the CSV.
    if batch["batch_status"] in (
        "CREATED",
        "EXTRACTED",
    ):

        run_script(
            "generate_postgres_cdc_csv.py",
            [
                "--batch-id",
                str(batch_id),
            ],
        )

    batch = get_batch(batch_id)

    require(
        batch["batch_status"] in (
            "EXTRACTED",
            "SUBMITTED",
        ),
        "Unexpected extraction batch status.",
    )

    csv_path = verify_csv(batch)

    # Reuse existing Snowflake automation.
    run_script(
        "run_pipeline.py",
        [
            "--entity", entity,
            "--file", str(csv_path),
        ],
    )

    # Verify downstream records and acknowledge.
    run_script(
        "reconcile_postgres_batch.py",
        [
            "--batch-id", str(batch_id),
            "--acknowledge",
        ],
    )

    completed = verify_completion(batch_id)

    elapsed = time.perf_counter() - started

    print("\n" + "=" * 65)

    print("END-TO-END BATCH SUCCESSFUL")

    print(
        "PostgreSQL batch :",
        batch_id,
    )

    print(
        "Snowflake batch  :",
        completed["snowflake_batch_id"],
    )

    print(
        "Entity           :",
        entity,
    )

    print(
        "Acknowledged     :",
        completed["acknowledged_events"],
    )

    print(
        "Quarantine       :",
        completed["quarantine_record_count"],
    )

    print(
        f"Duration         : {elapsed:.2f} seconds"
    )

    print("=" * 65)

    return completed["acknowledged_events"]


# ============================================
# 15. PROCESS ALL ENTITIES
# ============================================

def process_all_entities(
    entities,
    batch_size,
    max_batches,
):

    ordered_entities = sorted(
        entities,
        key=lambda name: entities[name]["priority"],
    )

    completed_batches = 0
    acknowledged_events = 0

    while completed_batches < max_batches:

        unfinished = find_unfinished_batch()

        if unfinished:

            entity = unfinished["entity_name"]

        else:

            entity = None

            for name in ordered_entities:

                status = get_entity_status(name)

                if status["pending_events"] == 0:
                    continue

                dependencies = entities[name].get(
                    "dependencies", []
                )

                if all(
                    get_entity_status(parent)[
                        "pending_events"
                    ] == 0

                    for parent in dependencies
                ):

                    entity = name
                    break

            if entity is None:

                pending = sum(
                    get_entity_status(name)[
                        "pending_events"
                    ]
                    for name in ordered_entities
                )

                require(
                    pending == 0,
                    "Pending events remain but no "
                    "entity can be processed.",
                )

                print("\nALL ENTITIES COMPLETED")

                break

        processed = process_entity(
            entity,
            entities,
            batch_size,
        )

        require(
            processed > 0,
            "No progress detected. Pipeline stopped.",
        )

        completed_batches += 1
        acknowledged_events += processed

    print("\n" + "=" * 65)

    print("MULTI-ENTITY EXECUTION SUMMARY")

    print(
        "Completed batches :",
        completed_batches,
    )

    print(
        "Acknowledged events:",
        acknowledged_events,
    )

    print(
        "Remaining events   :",
        sum(
            get_entity_status(name)["pending_events"]
            for name in ordered_entities
        ),
    )

    print("=" * 65)


# ============================================
# 16. MAIN PIPELINE WRAPPER
# ============================================

def main():

    entities = load_entities()

    parser = argparse.ArgumentParser(
        description=(
            "ZebraMart PostgreSQL-to-Snowflake "
            "pipeline orchestrator"
        )
    )

    mode = parser.add_mutually_exclusive_group(
        required=True
    )

    mode.add_argument(
        "--entity",
        type=str.upper,
        choices=list(entities),
    )

    mode.add_argument(
        "--all",
        action="store_true",
    )

    parser.add_argument(
        "--batch-size",
        type=int,
        default=DEFAULT_BATCH_SIZE,
    )

    parser.add_argument(
        "--max-batches",
        type=int,
        default=20,
    )

    args = parser.parse_args()

    if not 1 <= args.batch_size <= MAX_BATCH_SIZE:

        parser.error(
            "Batch size must be between 1 and 10000."
        )

    if not 1 <= args.max_batches <= 100:

        parser.error(
            "Max batches must be between 1 and 100."
        )

    print("=" * 65)

    print(
        "ZEBRAMART - POSTGRESQL TO SNOWFLAKE PIPELINE"
    )

    print("=" * 65)

    with get_postgres_connection() as lock_connection:

        lock_connection.autocommit = True

        acquire_wrapper_lock(lock_connection)

        try:

            if args.all:

                process_all_entities(
                    entities,
                    args.batch_size,
                    args.max_batches,
                )

            else:

                process_entity(
                    args.entity,
                    entities,
                    args.batch_size,
                )

        finally:

            release_wrapper_lock(lock_connection)


if __name__ == "__main__":

    try:

        main()

    except Exception as error:

        print(
            f"\nPIPELINE STOPPED: {error}",
            file=sys.stderr,
        )

        sys.exit(1)