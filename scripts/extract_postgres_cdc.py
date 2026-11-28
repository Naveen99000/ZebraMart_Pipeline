import argparse
from pathlib import Path

import yaml
from psycopg.rows import dict_row

from postgres_connection import get_postgres_connection


ROOT = Path(__file__).resolve().parent.parent

LOCK_NAMESPACE = 391
LOCK_ID = 2

DEFAULT_BATCH_SIZE = 1000
MAX_BATCH_SIZE = 10000


# ============================================
# 1. LOAD ENTITY CONFIGURATION
# ============================================

def load_entities():

    config_path = ROOT / "config" / "entities.yaml"

    with config_path.open("r", encoding="utf-8") as file:
        config = yaml.safe_load(file)

    return config["entities"]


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
# 3. FIND EXISTING UNFINISHED BATCH
# ============================================

def find_unfinished_batch(cursor):

    cursor.execute("""
        SELECT
            extraction_batch_id,
            entity_name,
            batch_status,
            event_count,
            file_name,
            snowflake_batch_id
        FROM control.extraction_batches
        WHERE batch_status <> 'SUCCESS'
        ORDER BY created_at;
    """)

    batches = cursor.fetchall()

    if len(batches) > 1:

        raise RuntimeError(
            "Multiple unfinished batches detected."
        )

    return batches[0] if batches else None


# ============================================
# 4. CHECK PARENT DEPENDENCIES
# ============================================

def check_dependencies(
    cursor,
    entity,
    entities
):

    dependencies = entities[entity].get(
        "dependencies", []
    )

    for parent in dependencies:

        cursor.execute(
            """
            SELECT COUNT(*) AS pending
            FROM control.pending_events_vw
            WHERE entity_name = %s;
            """,
            (parent,),
        )

        pending = cursor.fetchone()["pending"]

        if pending > 0:

            raise RuntimeError(
                f"{entity} is blocked by {parent}: "
                f"{pending} pending events."
            )


# ============================================
# 5. FETCH ELIGIBLE EVENTS
# ============================================

def fetch_candidates(cursor, entity, batch_size):

    cursor.execute(
        """
        SELECT
            event_id,
            entity_name,
            business_key,
            operation,
            source_version
        FROM control.extraction_candidates_vw
        WHERE entity_name = %s
        ORDER BY event_id
        LIMIT %s;
        """,
        (entity, batch_size),
    )

    return cursor.fetchall()


# ============================================
# 6. VALIDATE SELECTED EVENTS
# ============================================

def validate_candidates(events, entity):

    event_ids = [
        event["event_id"]
        for event in events
    ]

    business_keys = [
        event["business_key"]
        for event in events
    ]

    if len(event_ids) != len(set(event_ids)):

        raise RuntimeError(
            "Duplicate event IDs detected."
        )

    if len(business_keys) != len(set(business_keys)):

        raise RuntimeError(
            "Duplicate business keys detected."
        )

    for event in events:

        if event["entity_name"] != entity:

            raise RuntimeError(
                "Unexpected entity detected."
            )

        if event["source_version"] <= 0:

            raise RuntimeError(
                "Invalid source version detected."
            )


# ============================================
# 7. REGISTER EXTRACTION BATCH
# ============================================

def register_batch(cursor, entity, events):

    cursor.execute(
        """
        INSERT INTO control.extraction_batches (
            entity_name,
            event_count
        )
        VALUES (%s, %s)
        RETURNING extraction_batch_id;
        """,
        (entity, len(events)),
    )

    batch_id = cursor.fetchone()[
        "extraction_batch_id"
    ]

    assignments = [
        (batch_id, event["event_id"])
        for event in events
    ]

    cursor.executemany(
        """
        INSERT INTO control.extraction_batch_events (
            extraction_batch_id,
            event_id
        )
        VALUES (%s, %s);
        """,
        assignments,
    )

    cursor.execute(
        """
        SELECT COUNT(*) AS assigned
        FROM control.extraction_batch_events
        WHERE extraction_batch_id = %s;
        """,
        (batch_id,),
    )

    assigned = cursor.fetchone()["assigned"]

    if assigned != len(events):

        raise RuntimeError(
            "Batch assignment count mismatch."
        )

    return batch_id


# ============================================
# 8. DISPLAY EXTRACTION SUMMARY
# ============================================

def display_summary(entity, events):

    print(f"Entity          : {entity}")
    print(f"Eligible events : {len(events)}")

    if not events:
        return

    versions = [
        event["source_version"]
        for event in events
    ]

    print(f"Minimum version : {min(versions)}")
    print(f"Maximum version : {max(versions)}")

    print(
        f"First event ID  : {events[0]['event_id']}"
    )

    print(
        f"Last event ID   : {events[-1]['event_id']}"
    )

    print("\nSample events:")

    for event in events[:5]:

        print(
            event["event_id"],
            event["business_key"],
            event["operation"],
            event["source_version"],
        )


# ============================================
# 9. MAIN EXTRACTION ENGINE
# ============================================

def main():

    entities = load_entities()

    parser = argparse.ArgumentParser(
        description="ZebraMart CDC extraction engine"
    )

    parser.add_argument(
        "--entity",
        required=True,
        type=str.upper,
        choices=list(entities),
    )

    parser.add_argument(
        "--batch-size",
        type=int,
        default=DEFAULT_BATCH_SIZE,
    )

    mode = parser.add_mutually_exclusive_group(
        required=True
    )

    mode.add_argument(
        "--dry-run",
        action="store_true",
    )

    mode.add_argument(
        "--register",
        action="store_true",
    )

    args = parser.parse_args()

    if not 1 <= args.batch_size <= MAX_BATCH_SIZE:

        parser.error(
            "Batch size must be between 1 and 10000."
        )

    print("=" * 65)
    print("ZEBRAMART - POSTGRESQL CDC EXTRACTION")
    print("=" * 65)

    batch_id = None

    with get_postgres_connection() as connection:

        with connection.cursor(
            row_factory=dict_row
        ) as cursor:

            acquire_lock(cursor)

            existing = find_unfinished_batch(cursor)

            if existing:

                print("\nUNFINISHED BATCH DETECTED")

                print(
                    "Batch ID :",
                    existing["extraction_batch_id"],
                )

                print(
                    "Entity   :",
                    existing["entity_name"],
                )

                print(
                    "Status   :",
                    existing["batch_status"],
                )

                print(
                    "Events   :",
                    existing["event_count"],
                )

                print(
                    "Recover this batch before "
                    "registering another."
                )

                return

            check_dependencies(
                cursor,
                args.entity,
                entities,
            )

            events = fetch_candidates(
                cursor,
                args.entity,
                args.batch_size,
            )

            validate_candidates(
                events,
                args.entity,
            )

            display_summary(
                args.entity,
                events,
            )

            if not events:

                print("\nNO ELIGIBLE EVENTS")
                return

            if args.dry_run:

                print("\nDRY RUN SUCCESSFUL")
                print("No batch registered.")
                return

            batch_id = register_batch(
                cursor,
                args.entity,
                events,
            )

    # Connection context commits successfully
    # before this message is displayed.

    print("\nBATCH REGISTRATION SUCCESSFUL")
    print(f"Extraction batch ID : {batch_id}")
    print("Batch status        : CREATED")
    print(f"Assigned events     : {len(events)}")


if __name__ == "__main__":
    main()