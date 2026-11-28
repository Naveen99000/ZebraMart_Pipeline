
import hashlib
import json
import os

from datetime import datetime, timezone
from getpass import getpass
from pathlib import Path

import snowflake.connector
from dotenv import load_dotenv


ROOT = Path(__file__).resolve().parent.parent

DATABASE = "ZEBRA_DB"
WAREHOUSE = "ZEBRA_WH"

load_dotenv(ROOT / ".env")

EXPORT_TIME = datetime.now(timezone.utc).strftime(
    "%Y%m%dT%H%M%S%fZ"
)

EXPORT_DIR = (
    ROOT / "archive" / "snowflake_ddl" / EXPORT_TIME
)

REPORT_DIR = ROOT / "docs" / "inventory"

EXPORT_REPORT = []


def get_connection():

    required_variables = [
        "SNOWFLAKE_ACCOUNT",
        "SNOWFLAKE_USER",
        "SNOWFLAKE_ROLE",
        "SNOWFLAKE_PRIVATE_KEY_FILE",
    ]

    missing = [
        name for name in required_variables
        if not os.getenv(name)
    ]

    if missing:
        raise RuntimeError(
            f"Missing environment variables: {missing}"
        )

    key_file = Path(
        os.environ["SNOWFLAKE_PRIVATE_KEY_FILE"]
    ).expanduser()

    if not key_file.is_file():
        raise FileNotFoundError(
            "Snowflake private key file not found"
        )

    passphrase = getpass(
        "Enter Snowflake private key passphrase: "
    )

    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user=os.environ["SNOWFLAKE_USER"],
        role=os.environ["SNOWFLAKE_ROLE"],
        private_key_file=str(key_file),
        private_key_file_pwd=passphrase,
        authenticator="SNOWFLAKE_JWT",
        warehouse=WAREHOUSE,
        enable_server_session_keep_alive_auto_detection=False,
        database=DATABASE,
        schema="RAW",
        session_parameters={
            "TIMEZONE": "UTC",
            "QUERY_TAG": "ZEBRAMART_DDL_EXPORT",
        },
    )


def export_ddl(cursor, object_type, object_name, filename):

    print(f"Exporting {object_type}: {object_name}")

    cursor.execute(
        "SELECT GET_DDL(%s, %s, TRUE)",
        (object_type, object_name),
    )

    row = cursor.fetchone()

    if not row or not row[0]:
        raise RuntimeError(
            f"Empty DDL returned for {object_name}"
        )

    ddl = row[0]

    content = (
        f"-- Project: ZebraMart\n"
        f"-- Object type: {object_type}\n"
        f"-- Object name: {object_name}\n"
        f"-- Exported at: {EXPORT_TIME}\n"
        f"-- Reference snapshot: do not execute blindly\n\n"
        f"{ddl.rstrip()}\n"
    )

    file_path = EXPORT_DIR / filename

    file_path.write_text(
        content,
        encoding="utf-8",
    )

    checksum = hashlib.sha256(
        file_path.read_bytes()
    ).hexdigest()

    EXPORT_REPORT.append({
        "object_type": object_type,
        "object_name": object_name,
        "file": str(file_path.relative_to(ROOT)),
        "size_bytes": file_path.stat().st_size,
        "sha256": checksum,
        "status": "EXPORTED",
    })

    print(f"Saved: {filename}")


def main():

    EXPORT_DIR.mkdir(
        parents=True,
        exist_ok=False,
    )

    REPORT_DIR.mkdir(
        parents=True,
        exist_ok=True,
    )

    connection = None
    cursor = None
    status = "FAILED"

    try:

        connection = get_connection()
        cursor = connection.cursor()

        cursor.execute("""
            SELECT
                CURRENT_ACCOUNT(),
                CURRENT_ROLE(),
                CURRENT_DATABASE(),
                CURRENT_WAREHOUSE()
        """)

        context = cursor.fetchone()

        print("\nSnowflake connection successful")
        print(f"Role: {context[1]}")
        print(f"Database: {context[2]}")
        print(f"Warehouse: {context[3]}\n")

        export_ddl(
            cursor,
            "DATABASE",
            DATABASE,
            "01_ZEBRA_DB_FULL_DDL.sql",
        )

        export_ddl(
            cursor,
            "WAREHOUSE",
            WAREHOUSE,
            "02_ZEBRA_WH_DDL.sql",
        )

        cursor.execute("""
            SELECT SCHEMA_NAME
            FROM ZEBRA_DB.INFORMATION_SCHEMA.SCHEMATA
            WHERE SCHEMA_NAME <> 'INFORMATION_SCHEMA'
            ORDER BY SCHEMA_NAME
        """)

        schemas = [
            row[0] for row in cursor.fetchall()
        ]

        for index, schema in enumerate(schemas, start=3):

            export_ddl(
                cursor,
                "SCHEMA",
                f"{DATABASE}.{schema}",
                f"{index:02d}_{schema}_DDL.sql",
            )

        status = "SUCCESS"

    finally:

        if cursor is not None:
            cursor.close()

        if connection is not None:
            connection.close()

        report = {
            "project": "ZebraMart",
            "database": DATABASE,
            "warehouse": WAREHOUSE,
            "export_time_utc": EXPORT_TIME,
            "status": status,
            "total_exported_files": len(EXPORT_REPORT),
            "exports": EXPORT_REPORT,
        }

        report_path = (
            REPORT_DIR
            / f"ddl_export_{EXPORT_TIME}.json"
        )

        report_path.write_text(
            json.dumps(report, indent=4),
            encoding="utf-8",
        )

        print("\nDDL export summary")
        print(f"Status: {status}")
        print(f"Files exported: {len(EXPORT_REPORT)}")
        print(f"Export directory: {EXPORT_DIR}")
        print(f"Report: {report_path}")


if __name__ == "__main__":
    main()
