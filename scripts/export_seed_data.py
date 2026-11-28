
import hashlib
import json

from datetime import datetime, timezone
from pathlib import Path

from export_snowflake_ddl import get_connection


ROOT = Path(__file__).resolve().parent.parent

DATABASE = "ZEBRA_DB"

EXPORT_TIME = datetime.now(timezone.utc).strftime(
    "%Y%m%dT%H%M%S%fZ"
)

OUTPUT = (
    ROOT / "archive" / "seed_exports" / EXPORT_TIME
)

REPORT_DIR = ROOT / "docs" / "inventory"

SEED_TABLES = [
    ("MASTER_DATA", "FOOD_TYPE_MASTER", 4),
    ("MASTER_DATA", "FOOD_TYPE_MAPPING", 6),
    ("MASTER_DATA", "STATUS_MASTER", 6),
    ("MASTER_DATA", "CURRENCY_MASTER", 1),
    ("CONTROL", "SOURCE_PROCESSING_POLICY", 5),
    ("CONTROL", "SOURCE_INGESTION_CONFIG", 5),
    ("CONTROL", "PIPELINE_ORCHESTRATION_POLICY", 5),
    ("CONTROL", "PIPELINE_ENTITY_DEPENDENCY", 3),
    ("CONTROL", "SNOWPIPE_INGESTION_CONFIG", 10),
]


def quote_identifier(value):
    return '"' + value.replace('"', '""') + '"'


def sql_string(value):

    escaped = (
        str(value)
        .replace("\\", "\\\\")
        .replace("'", "''")
    )

    return "'" + escaped + "'"


def sql_literal(value, data_type):

    if value is None:
        return "NULL"

    if data_type == "BOOLEAN":
        return "TRUE" if value else "FALSE"

    if data_type in {
        "NUMBER",
        "DECIMAL",
        "NUMERIC",
        "FLOAT",
        "DOUBLE",
        "REAL",
        "INTEGER",
    }:
        return str(value)

    if data_type in {
        "ARRAY",
        "OBJECT",
        "VARIANT",
    }:

        if not isinstance(value, str):
            value = json.dumps(value)

        expression = (
            f"PARSE_JSON({sql_string(value)})"
        )

        if data_type == "ARRAY":
            return f"TO_ARRAY({expression})"

        if data_type == "OBJECT":
            return f"TO_OBJECT({expression})"

        return expression

    if data_type == "DATE":
        return f"TO_DATE({sql_string(value)})"

    if data_type.startswith("TIMESTAMP"):

        timestamp_type = data_type.split("(")[0]

        return (
            f"TO_{timestamp_type}"
            f"({sql_string(value)})"
        )

    if data_type in {
        "TEXT",
        "VARCHAR",
        "CHAR",
        "CHARACTER",
        "STRING",
    }:
        return sql_string(value)

    raise ValueError(
        f"Unsupported seed data type: {data_type}"
    )


def export_table(cursor, index, schema, table, expected):

    qualified = f"{DATABASE}.{schema}.{table}"

    cursor.execute("""
        SELECT COLUMN_NAME, DATA_TYPE
        FROM ZEBRA_DB.INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = %s
          AND TABLE_NAME = %s
        ORDER BY ORDINAL_POSITION
    """, (schema, table))

    metadata = cursor.fetchall()

    if not metadata:
        raise RuntimeError(
            f"No column metadata: {qualified}"
        )

    columns = [
        row[0] for row in metadata
    ]

    types = [
        row[1] for row in metadata
    ]

    column_sql = ", ".join(
        quote_identifier(column)
        for column in columns
    )

    cursor.execute(
        f"SELECT {column_sql} "
        f"FROM {qualified} "
        f"ORDER BY {column_sql}"
    )

    rows = cursor.fetchall()

    if len(rows) != expected:
        raise RuntimeError(
            f"{qualified}: expected {expected}, "
            f"found {len(rows)}"
        )

    # Prevent accidental activation of AWS routing.

    if table == "SNOWPIPE_INGESTION_CONFIG":

        channel_index = columns.index(
            "INGESTION_CHANNEL"
        )

        active_index = columns.index(
            "IS_ACTIVE"
        )

        for row in rows:

            if (
                row[channel_index] == "AWS_S3"
                and row[active_index] is not False
            ):
                raise RuntimeError(
                    "AWS channel must remain inactive"
                )

    statements = [
        "-- Project: ZebraMart",
        f"-- Seed table: {qualified}",
        f"-- Expected records: {expected}",
        "-- Intended for an empty deployment target.",
        "-- Do not execute against populated tables.",
        "",
        "EXECUTE IMMEDIATE $$",
        "DECLARE",
        "    V_COUNT NUMBER;",
        "    E_NOT_EMPTY EXCEPTION "
        "(-20001, 'Seed target is not empty');",
        "BEGIN",
        f"    SELECT COUNT(*) INTO :V_COUNT "
        f"FROM {qualified};",
        "",
        "    IF (V_COUNT <> 0) THEN",
        "        RAISE E_NOT_EMPTY;",
        "    END IF;",
        "",
        "    BEGIN TRANSACTION;",
        "",
    ]

    for row in rows:

        values = ", ".join(
            sql_literal(value, data_type)
            for value, data_type in zip(row, types)
        )

        statements.extend([
            f"    INSERT INTO {qualified}",
            f"        ({column_sql})",
            f"    SELECT {values};",
            "",
        ])

    statements.extend([
        "    COMMIT;",
        "EXCEPTION",
        "    WHEN OTHER THEN",
        "        ROLLBACK;",
        "        RAISE;",
        "END;",
        "$$;",
        "",
    ])

    filename = (
        f"{index:02d}_"
        f"{schema.lower()}__"
        f"{table.lower()}_seed.sql"
    )

    path = OUTPUT / filename

    path.write_text(
        "\n".join(statements),
        encoding="utf-8",
    )

    print(
        f"EXPORTED: {qualified} "
        f"({len(rows)} records)"
    )

    return {
        "schema": schema,
        "table": table,
        "expected_records": expected,
        "exported_records": len(rows),
        "file": str(path.relative_to(ROOT)),
        "size_bytes": path.stat().st_size,
        "sha256": hashlib.sha256(
            path.read_bytes()
        ).hexdigest(),
        "status": "EXPORTED",
    }


def main():

    OUTPUT.mkdir(
        parents=True,
        exist_ok=False,
    )

    REPORT_DIR.mkdir(
        parents=True,
        exist_ok=True,
    )

    results = []
    connection = None
    cursor = None
    status = "FAILED"

    try:

        connection = get_connection()
        cursor = connection.cursor()

        for index, item in enumerate(
            SEED_TABLES,
            start=1,
        ):

            schema, table, expected = item

            result = export_table(
                cursor,
                index,
                schema,
                table,
                expected,
            )

            results.append(result)

        status = "SUCCESS"

    finally:

        if cursor is not None:
            cursor.close()

        if connection is not None:
            connection.close()

        report = {
            "project": "ZebraMart",
            "export_time_utc": EXPORT_TIME,
            "status": status,
            "expected_tables": len(SEED_TABLES),
            "exported_tables": len(results),
            "expected_records": sum(
                item[2] for item in SEED_TABLES
            ),
            "exported_records": sum(
                item["exported_records"]
                for item in results
            ),
            "tables": results,
        }

        report_path = (
            REPORT_DIR
            / f"seed_export_{EXPORT_TIME}.json"
        )

        report_path.write_text(
            json.dumps(report, indent=4),
            encoding="utf-8",
        )

        print("\nSEED EXPORT SUMMARY")
        print(f"Status: {status}")
        print(
            f"Tables: "
            f"{report['exported_tables']}"
        )
        print(
            f"Records: "
            f"{report['exported_records']}"
        )
        print(f"Output: {OUTPUT}")
        print(f"Report: {report_path}")


if __name__ == "__main__":
    main()
