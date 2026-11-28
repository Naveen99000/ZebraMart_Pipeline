
import hashlib
import json
import shutil

from collections import Counter
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
SQL_DIR = ROOT / "sql"
REPORT_DIR = ROOT / "docs" / "inventory"


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def latest_report(pattern):

    reports = sorted(REPORT_DIR.glob(pattern))

    if not reports:
        raise FileNotFoundError(pattern)

    report = json.loads(
        reports[-1].read_text(encoding="utf-8")
    )

    if report["status"] != "SUCCESS":
        raise RuntimeError(
            f"Export is not successful: {reports[-1]}"
        )

    return report


def main():

    object_report = latest_report(
        "object_export_*.json"
    )

    seed_report = latest_report(
        "seed_export_*.json"
    )

    ddl_report = latest_report(
        "ddl_export_*.json"
    )

    if object_report["exported_objects"] != 185:
        raise RuntimeError("Expected 185 objects")

    if seed_report["exported_records"] != 45:
        raise RuntimeError("Expected 45 seed records")

    if seed_report["exported_tables"] != 9:
        raise RuntimeError("Expected 9 seed tables")

    object_root = (
        ROOT
        / "archive"
        / "object_exports"
        / object_report["export_time_utc"]
    )

    planned = []

    # Individual object definitions.

    for item in object_report["objects"]:

        source = ROOT / item["file"]

        destination = (
            SQL_DIR / source.relative_to(object_root)
        )

        planned.append({
            "source": source,
            "destination": destination,
            "sha256": item["sha256"],
            "category": "OBJECT_DDL",
            "object_type": item["type"],
        })

    # Master and control seed scripts.

    for item in seed_report["tables"]:

        source = ROOT / item["file"]

        destination = (
            SQL_DIR / "12_seed_data" / source.name
        )

        planned.append({
            "source": source,
            "destination": destination,
            "sha256": item["sha256"],
            "category": "SEED_DATA",
            "object_type": "SEED",
        })

    # Warehouse definition only.
    # Do not copy recursive database/schema snapshots
    # into the active deployment directories.

    warehouses = [
        item for item in ddl_report["exports"]
        if item["object_type"] == "WAREHOUSE"
    ]

    if len(warehouses) != 1:
        raise RuntimeError(
            "Expected exactly one warehouse definition"
        )

    item = warehouses[0]

    planned.append({
        "source": ROOT / item["file"],
        "destination": (
            SQL_DIR
            / "01_infrastructure"
            / "02_warehouse.sql"
        ),
        "sha256": item["sha256"],
        "category": "INFRASTRUCTURE",
        "object_type": "WAREHOUSE",
    })

    # Validate every source and destination
    # before copying any files.

    destinations = set()

    for item in planned:

        source = item["source"]
        destination = item["destination"]

        if not source.is_file():
            raise FileNotFoundError(source)

        if sha256(source) != item["sha256"]:
            raise RuntimeError(
                f"Source checksum mismatch: {source}"
            )

        if destination in destinations:
            raise RuntimeError(
                f"Duplicate destination: {destination}"
            )

        destinations.add(destination)

        if destination.exists():

            if sha256(destination) != item["sha256"]:
                raise RuntimeError(
                    f"Destination conflict: {destination}"
                )

    results = []

    for item in planned:

        source = item["source"]
        destination = item["destination"]

        destination.parent.mkdir(
            parents=True,
            exist_ok=True,
        )

        if not destination.exists():
            shutil.copy2(source, destination)

        if sha256(destination) != item["sha256"]:
            raise RuntimeError(
                f"Copy verification failed: {destination}"
            )

        results.append({
            "file": destination.relative_to(
                ROOT
            ).as_posix(),
            "category": item["category"],
            "object_type": item["object_type"],
            "sha256": item["sha256"],
            "size_bytes": destination.stat().st_size,
        })

    # Explicit non-destructive database/schema bootstrap.

    bootstrap = (
        SQL_DIR
        / "01_infrastructure"
        / "01_database_and_schemas.sql"
    )

    schemas = [
        "RAW",
        "STAGING",
        "MASTER_DATA",
        "CURATED",
        "CONTROL",
        "DELTA_WORK",
        "ORCHESTRATION",
        "ANALYTICS",
        "PUBLIC",
    ]

    bootstrap_sql = (
        "-- ZebraMart infrastructure bootstrap\n\n"
        "CREATE DATABASE IF NOT EXISTS ZEBRA_DB;\n\n"
        + "\n".join(
            f"CREATE SCHEMA IF NOT EXISTS "
            f"ZEBRA_DB.{schema};"
            for schema in schemas
        )
        + "\n"
    )

    if bootstrap.exists():

        if bootstrap.read_text(
            encoding="utf-8"
        ) != bootstrap_sql:

            raise RuntimeError(
                "Bootstrap file conflict"
            )

    else:

        bootstrap.write_text(
            bootstrap_sql,
            encoding="utf-8",
        )

    results.append({
        "file": bootstrap.relative_to(
            ROOT
        ).as_posix(),
        "category": "INFRASTRUCTURE",
        "object_type": "BOOTSTRAP",
        "sha256": sha256(bootstrap),
        "size_bytes": bootstrap.stat().st_size,
    })

    counts = Counter(
        item["category"] for item in results
    )

    manifest = {
        "project": "ZebraMart",
        "created_at_utc": datetime.now(
            timezone.utc
        ).isoformat(),
        "status": "PACKAGED_NOT_DEPLOYMENT_TESTED",
        "total_files": len(results),
        "counts_by_category": dict(counts),
        "files": results,
    }

    manifest_path = (
        SQL_DIR / "package_manifest.json"
    )

    manifest_path.write_text(
        json.dumps(manifest, indent=4),
        encoding="utf-8",
    )

    print("\nSQL PACKAGE SUMMARY")

    for category, count in sorted(counts.items()):
        print(f"{category}: {count}")

    print(f"Total SQL files: {len(results)}")
    print("Checksum verification: PASS")
    print(f"Manifest: {manifest_path}")
    print("No Snowflake objects modified")


if __name__ == "__main__":
    main()
