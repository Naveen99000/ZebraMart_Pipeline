
import hashlib
import json
import re

from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

from export_snowflake_ddl import get_connection


ROOT = Path(__file__).resolve().parent.parent
DATABASE = "ZEBRA_DB"

EXPORT_TIME = datetime.now(timezone.utc).strftime(
    "%Y%m%dT%H%M%S%fZ"
)

OUTPUT = (
    ROOT / "archive" / "object_exports" / EXPORT_TIME
)

REPORT_DIR = ROOT / "docs" / "inventory"

SCHEMA_FOLDERS = {
    "CONTROL": "02_control",
    "MASTER_DATA": "03_master_data",
    "RAW": "04_raw",
    "STAGING": "05_staging",
    "CURATED": "06_curated",
    "ORCHESTRATION": "09_orchestration",
    "ANALYTICS": "10_analytics",
    "DELTA_WORK": "11_delta_work",
    "PUBLIC": "01_infrastructure",
}

TYPE_FOLDERS = {
    "TABLE": "tables",
    "VIEW": "views",
    "PROCEDURE": "procedures",
    "FUNCTION": "functions",
    "SEQUENCE": "sequences",
    "STAGE": "stages",
    "FILE_FORMAT": "file_formats",
    "PIPE": "pipes",
    "TASK": "tasks",
}


def quote_identifier(value):
    return '"' + value.replace('"', '""') + '"'


def qualified_name(schema, name):
    return ".".join(
        quote_identifier(part)
        for part in (DATABASE, schema, name)
    )


def query_rows(cursor, sql):

    cursor.execute(sql)

    columns = [
        column[0].lower()
        for column in cursor.description
    ]

    return [
        dict(zip(columns, row))
        for row in cursor.fetchall()
    ]


def split_arguments(signature):

    text = signature.strip()[1:-1].strip()

    if not text:
        return []

    parts = []
    start = 0
    depth = 0

    for index, char in enumerate(text):

        if char == "(":
            depth += 1

        elif char == ")":
            depth -= 1

        elif char == "," and depth == 0:
            parts.append(text[start:index].strip())
            start = index + 1

    parts.append(text[start:].strip())

    return parts


def argument_types(signature):

    types = []

    for argument in split_arguments(signature):

        match = re.fullmatch(
            r'(?:"(?:[^"]|"")*"|\w+)\s+(.+)',
            argument
        )

        if not match:
            raise ValueError(
                f"Unsupported argument: {argument}"
            )

        data_type = match.group(1).strip()

        if " DEFAULT " in data_type.upper():
            raise ValueError(
                f"Default argument requires review: {argument}"
            )

        types.append(data_type)

    return "(" + ", ".join(types) + ")"


def classify_object(schema, name, object_type):

    if schema == "RAW":

        if (
            "SNOWPIPE" in name
            or name.endswith("_S3_LANDING")
            or name == "ZEBRAMART_S3_STAGE"
            or object_type == "PIPE"
        ):
            return "08_snowpipe"

    if schema == "CURATED":

        if (
            "CUSTOMER_HISTORY" in name
            or name == "DIM_CUSTOMER_HISTORY"
        ):
            return "07_scd2"

    return SCHEMA_FOLDERS[schema]


def discover_objects(cursor):

    objects = []

    rows = query_rows(cursor, """
        SELECT
            TABLE_SCHEMA,
            TABLE_NAME,
            TABLE_TYPE
        FROM ZEBRA_DB.INFORMATION_SCHEMA.TABLES
        WHERE TABLE_SCHEMA <> 'INFORMATION_SCHEMA'
        ORDER BY TABLE_SCHEMA, TABLE_NAME
    """)

    for row in rows:

        object_type = {
            "BASE TABLE": "TABLE",
            "VIEW": "VIEW",
        }.get(row["table_type"])

        if not object_type:
            raise ValueError(
                f"Unsupported table type: {row}"
            )

        objects.append({
            "schema": row["table_schema"],
            "name": row["table_name"],
            "type": object_type,
            "signature": "",
        })

    for object_type in ("PROCEDURE", "FUNCTION"):

        rows = query_rows(cursor, f"""
            SELECT
                {object_type}_SCHEMA AS SCHEMA_NAME,
                {object_type}_NAME AS OBJECT_NAME,
                ARGUMENT_SIGNATURE
            FROM ZEBRA_DB.INFORMATION_SCHEMA.{object_type}S
            WHERE {object_type}_SCHEMA
                <> 'INFORMATION_SCHEMA'
        """)

        for row in rows:

            objects.append({
                "schema": row["schema_name"],
                "name": row["object_name"],
                "type": object_type,
                "signature": argument_types(
                    row["argument_signature"]
                ),
            })

    rows = query_rows(cursor, """
        SELECT SEQUENCE_SCHEMA, SEQUENCE_NAME
        FROM ZEBRA_DB.INFORMATION_SCHEMA.SEQUENCES
        WHERE SEQUENCE_SCHEMA <> 'INFORMATION_SCHEMA'
    """)

    for row in rows:

        objects.append({
            "schema": row["sequence_schema"],
            "name": row["sequence_name"],
            "type": "SEQUENCE",
            "signature": "",
        })

    show_commands = {
        "STAGE": "SHOW STAGES",
        "FILE_FORMAT": "SHOW FILE FORMATS",
        "PIPE": "SHOW PIPES",
        "TASK": "SHOW TASKS",
    }

    for object_type, command in show_commands.items():

        rows = query_rows(
            cursor,
            f"{command} IN DATABASE {DATABASE}"
        )

        for row in rows:

            objects.append({
                "schema": row["schema_name"],
                "name": row["name"],
                "type": object_type,
                "signature": "",
            })

    return sorted(
        objects,
        key=lambda obj: (
            obj["schema"],
            obj["type"],
            obj["name"],
            obj["signature"],
        ),
    )


def export_object(cursor, obj):

    schema = obj["schema"]
    name = obj["name"]
    object_type = obj["type"]
    signature = obj["signature"]

    identifier = (
        qualified_name(schema, name) + signature
    )

    cursor.execute(
        "SELECT GET_DDL(%s, %s, TRUE)",
        (object_type, identifier),
    )

    row = cursor.fetchone()

    if not row or not row[0]:
        raise RuntimeError("Empty DDL returned")

    ddl = row[0]

    folder = classify_object(
        schema, name, object_type
    )

    directory = (
        OUTPUT
        / folder
        / TYPE_FOLDERS[object_type]
    )

    directory.mkdir(parents=True, exist_ok=True)

    safe_name = re.sub(
        r"[^A-Za-z0-9_-]",
        "_",
        f"{schema}__{name}"
    ).lower()

    if signature:

        signature_hash = hashlib.sha256(
            signature.encode("utf-8")
        ).hexdigest()[:12]

        safe_name += "__" + signature_hash

    path = directory / f"{safe_name}.sql"

    if path.exists():
        raise RuntimeError(
            f"Filename collision: {path.name}"
        )

    content = (
        "-- Project: ZebraMart\n"
        f"-- Object: {identifier}\n"
        f"-- Type: {object_type}\n"
        "-- Reference DDL: review before deployment\n\n"
        f"{ddl.rstrip()}\n"
    )

    path.write_text(content, encoding="utf-8")

    return {
        **obj,
        "status": "EXPORTED",
        "file": str(path.relative_to(ROOT)),
        "size_bytes": path.stat().st_size,
        "sha256": hashlib.sha256(
            path.read_bytes()
        ).hexdigest(),
    }


def main():

    OUTPUT.mkdir(parents=True, exist_ok=False)
    REPORT_DIR.mkdir(parents=True, exist_ok=True)

    results = []
    objects = []

    connection = None
    cursor = None
    status = "FAILED"

    try:

        connection = get_connection()
        cursor = connection.cursor()

        objects = discover_objects(cursor)

        print(f"Discovered objects: {len(objects)}")

        for index, obj in enumerate(objects, start=1):

            print(
                f"[{index}/{len(objects)}] "
                f"{obj['type']} "
                f"{obj['schema']}.{obj['name']}"
            )

            try:

                result = export_object(cursor, obj)

            except Exception as error:

                result = {
                    **obj,
                    "status": "FAILED",
                    "error": str(error),
                }

                print(f"FAILED: {error}")

            results.append(result)

        failed = sum(
            item["status"] == "FAILED"
            for item in results
        )

        status = "SUCCESS" if failed == 0 else "PARTIAL"

    finally:

        if cursor is not None:
            cursor.close()

        if connection is not None:
            connection.close()

        successful = [
            item for item in results
            if item["status"] == "EXPORTED"
        ]

        counts = Counter(
            item["type"] for item in successful
        )

        report = {
            "project": "ZebraMart",
            "database": DATABASE,
            "export_time_utc": EXPORT_TIME,
            "status": status,
            "discovered_objects": len(objects),
            "exported_objects": len(successful),
            "failed_objects": sum(
                item["status"] == "FAILED"
                for item in results
            ),
            "counts_by_type": dict(counts),
            "objects": results,
        }

        report_path = (
            REPORT_DIR
            / f"object_export_{EXPORT_TIME}.json"
        )

        report_path.write_text(
            json.dumps(report, indent=4),
            encoding="utf-8",
        )

        print("\nOBJECT EXPORT SUMMARY")
        print(f"Status: {status}")
        print(f"Discovered: {len(objects)}")
        print(f"Exported: {len(successful)}")
        print(f"Failed: {report['failed_objects']}")

        for object_type, count in sorted(counts.items()):
            print(f"{object_type}: {count}")

        print(f"Output: {OUTPUT}")
        print(f"Report: {report_path}")

    if status != "SUCCESS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
