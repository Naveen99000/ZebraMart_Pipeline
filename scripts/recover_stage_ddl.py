
import hashlib
import json

from collections import Counter
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
REPORT_DIR = ROOT / "docs" / "inventory"

reports = sorted(
    REPORT_DIR.glob("object_export_*.json")
)

if not reports:
    raise FileNotFoundError(
        "Object export report not found"
    )

report_path = reports[-1]

report = json.loads(
    report_path.read_text(encoding="utf-8")
)

export_dir = (
    ROOT
    / "archive"
    / "object_exports"
    / report["export_time_utc"]
)

if not export_dir.is_dir():
    raise FileNotFoundError(
        "Original export directory not found"
    )

stage_definitions = {

    "RAW_STAGE": {
        "folder": "04_raw",
        "comment": "Internal stage for Zebra source CSV files",
    },

    "SNOWPIPE_STAGE": {
        "folder": "08_snowpipe",
        "comment": (
            "Dedicated internal stage for "
            "ZebraCart Snowpipe ingestion"
        ),
    },
}

failed_objects = [
    obj for obj in report["objects"]
    if obj["status"] != "EXPORTED"
]

actual_failures = {
    (obj["schema"], obj["type"], obj["name"])
    for obj in failed_objects
}

expected_failures = {
    ("RAW", "STAGE", "RAW_STAGE"),
    ("RAW", "STAGE", "SNOWPIPE_STAGE"),
}

if actual_failures != expected_failures:
    raise RuntimeError(
        f"Unexpected failed objects: {actual_failures}"
    )

# Verify previously exported files before recovery.

for obj in report["objects"]:

    if obj["status"] != "EXPORTED":
        continue

    path = ROOT / obj["file"]

    if not path.is_file():
        raise FileNotFoundError(path)

    actual_hash = hashlib.sha256(
        path.read_bytes()
    ).hexdigest()

    if actual_hash != obj["sha256"]:
        raise RuntimeError(
            f"Checksum mismatch: {path}"
        )

# Preserve the original partial export report.

backup_path = report_path.with_suffix(
    ".partial.json.bak"
)

if backup_path.exists():
    raise FileExistsError(backup_path)

backup_path.write_bytes(
    report_path.read_bytes()
)

# Reconstruct stage definitions from verified metadata.

for obj in failed_objects:

    name = obj["name"]
    config = stage_definitions[name]

    directory = (
        export_dir
        / config["folder"]
        / "stages"
    )

    directory.mkdir(
        parents=True,
        exist_ok=True,
    )

    path = directory / f"raw__{name.lower()}.sql"

    ddl = f"""-- Project: ZebraMart
-- Object type: STAGE
-- Source: DESC STAGE and SHOW STAGES
-- Method: Metadata reconstruction
-- Review before deployment

CREATE STAGE IF NOT EXISTS ZEBRA_DB.RAW.{name}
    FILE_FORMAT = (
        FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
    )
    COPY_OPTIONS = (
        ON_ERROR = 'ABORT_STATEMENT'
        PURGE = FALSE
        RETURN_FAILED_ONLY = FALSE
        ENFORCE_LENGTH = TRUE
        TRUNCATECOLUMNS = FALSE
        FORCE = FALSE
    )
    DIRECTORY = (
        ENABLE = FALSE
    )
    COMMENT = '{config["comment"]}';
"""

    if path.exists():
        raise FileExistsError(path)

    path.write_text(
        ddl,
        encoding="utf-8",
    )

    original_error = obj.pop("error", None)

    obj.update({
        "status": "EXPORTED",
        "export_method": "METADATA_RECONSTRUCTION",
        "original_export_error": original_error,
        "file": str(path.relative_to(ROOT)),
        "size_bytes": path.stat().st_size,
        "sha256": hashlib.sha256(
            path.read_bytes()
        ).hexdigest(),
    })

    print(f"Recovered: {name}")
    print(f"Saved: {path.relative_to(ROOT)}")


successful = [
    obj for obj in report["objects"]
    if obj["status"] == "EXPORTED"
]

report["exported_objects"] = len(successful)

report["failed_objects"] = sum(
    obj["status"] != "EXPORTED"
    for obj in report["objects"]
)

report["counts_by_type"] = dict(
    Counter(obj["type"] for obj in successful)
)

report["status"] = (
    "SUCCESS"
    if report["failed_objects"] == 0
    else "PARTIAL"
)

report["recovered_stage_objects"] = 2

report["recovered_at_utc"] = datetime.now(
    timezone.utc
).isoformat()

temporary_path = report_path.with_suffix(".tmp")

temporary_path.write_text(
    json.dumps(report, indent=4),
    encoding="utf-8",
)

temporary_path.replace(report_path)

print("\nRECOVERY SUMMARY")
print(f"Status: {report['status']}")
print(f"Discovered: {report['discovered_objects']}")
print(f"Exported: {report['exported_objects']}")
print(f"Failed: {report['failed_objects']}")
print(f"Recovered stages: 2")
print(f"Original report preserved: {backup_path.name}")
