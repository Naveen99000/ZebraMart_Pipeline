import hashlib
import sys
from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]

MANIFEST = (
    ROOT
    / "aws/rds/config/postgres_deployment_manifest.yaml"
)


def require(condition, message):

    if not condition:
        raise RuntimeError(message)


def validate_file(relative_path):

    path = (ROOT / relative_path).resolve()

    require(
        path.is_relative_to(ROOT),
        f"File outside project directory: {relative_path}"
    )

    require(
        path.is_file(),
        f"Missing deployment file: {relative_path}"
    )

    content = path.read_bytes()

    require(
        bool(content.strip()),
        f"Empty deployment file: {relative_path}"
    )

    checksum = hashlib.sha256(content).hexdigest()

    return len(content), checksum


def main():

    print("=" * 80)
    print("ZEBRAMART - POSTGRESQL DEPLOYMENT PLAN")
    print("=" * 80)

    manifest = yaml.safe_load(
        MANIFEST.read_text(encoding="utf-8")
    )

    deployment = manifest["deployment"]

    require(
        deployment["enabled"] is False,
        "Deployment must remain disabled"
    )

    require(
        deployment["execution_mode"] == "plan_only",
        "Only plan validation is permitted"
    )

    require(
        deployment["company_approval_required"] is True,
        "Company approval is required"
    )

    require(
        deployment["stop_on_error"] is True,
        "Stop-on-error requirement must be enabled"
    )

    require(
        manifest["seed_data"]["enabled"] is False,
        "Automatic seed deployment is prohibited"
    )

    require(
        manifest["verification"]
        ["pipeline_execution_enabled"] is False,
        "Pipeline execution must remain disabled"
    )

    scripts = manifest["scripts"]

    require(
        len(scripts) == 12,
        "Expected exactly 12 deployment scripts"
    )

    orders = [
        script["order"]
        for script in scripts
    ]

    require(
        orders == list(range(1, 13)),
        "Invalid deployment order"
    )

    require(
        len({
            script["file"]
            for script in scripts
        }) == len(scripts),
        "Duplicate deployment scripts"
    )

    total_bytes = 0

    print("\n[1] DEPLOYMENT SCRIPTS\n")

    for script in scripts:

        require(
            script["review_required"] is True,
            f"Review requirement missing: {script['name']}"
        )

        expected_database = (
            "postgres"
            if script["order"] <= 2
            else "zebramart_db"
        )

        require(
            script["database"] == expected_database,
            f"Invalid database context: {script['name']}"
        )

        size, checksum = validate_file(
            script["file"]
        )

        total_bytes += size

        print(
            f"{script['order']:02d}. "
            f"{script['name']}"
        )

        print(f"    File     : {script['file']}")
        print(f"    Database : {script['database']}")
        print(f"    Phase    : {script['phase']}")
        print(f"    Size     : {size} bytes")
        print(f"    SHA256   : {checksum}")
        print("    Status   : PASS\n")

    print("[2] OPTIONAL SEED FILES\n")

    for file_name in manifest["seed_data"]["files"]:

        size, checksum = validate_file(file_name)

        print(f"File     : {file_name}")
        print(f"Size     : {size} bytes")
        print(f"SHA256   : {checksum}")
        print("Status   : AVAILABLE - DISABLED\n")

    print("[3] VERIFICATION SCRIPT\n")

    verification_script = manifest["verification"][
        "connection_script"
    ]

    validate_file(verification_script)

    print(f"File   : {verification_script}")
    print("Status : PASS")

    print("\n" + "=" * 80)
    print("DEPLOYMENT PLAN VALIDATION: SUCCESS")
    print(f"DDL scripts validated : {len(scripts)}")
    print(f"Total DDL size        : {total_bytes} bytes")
    print("Seed deployment       : DISABLED")
    print("SQL scripts executed  : 0")
    print("AWS resources created : 0")
    print("Execution mode        : PLAN ONLY")
    print("=" * 80)


if __name__ == "__main__":

    try:

        main()

    except Exception as exc:

        print(
            f"\nVALIDATION FAILED: {exc}",
            file=sys.stderr
        )

        sys.exit(1)