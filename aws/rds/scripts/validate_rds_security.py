import json
from pathlib import Path

import yaml


RDS_ROOT = Path(__file__).resolve().parents[1]

SECURITY_DIR = RDS_ROOT / "security"
CONFIG_DIR = RDS_ROOT / "config"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def main():

    print("=" * 65)
    print("ZEBRAMART - RDS NETWORK SECURITY VALIDATION")
    print("=" * 65)

    config = yaml.safe_load(
        (
            CONFIG_DIR / "rds_config.example.yaml"
        ).read_text(encoding="utf-8")
    )

    network = yaml.safe_load(
        (
            SECURITY_DIR / "network_requirements.yaml"
        ).read_text(encoding="utf-8")
    )

    ingress = json.loads(
        (
            SECURITY_DIR / "rds_ingress_rule.template.json"
        ).read_text(encoding="utf-8")
    )

    require(
        config["aws"]["enabled"] is False,
        "AWS deployment must remain disabled"
    )

    require(
        network["deployment"]["enabled"] is False,
        "Network deployment must remain disabled"
    )

    print("Deployment safety       : PASS")

    require(
        config["rds"]["publicly_accessible"] is False
        and network["network"]["database_access"]
        ["publicly_accessible"] is False,
        "Public database access is prohibited"
    )

    print("Private database access : PASS")

    require(
        network["network"]["database_subnets"]
        ["minimum_availability_zones"] >= 2,
        "At least two Availability Zones required"
    )

    print("Subnet requirements     : PASS")

    rules = ingress["IpPermissions"]

    require(
        len(rules) == 1,
        "Exactly one ingress rule expected"
    )

    rule = rules[0]

    require(
        rule["IpProtocol"] == "tcp",
        "Invalid database protocol"
    )

    require(
        rule["FromPort"] == 5432
        and rule["ToPort"] == 5432,
        "Invalid PostgreSQL port"
    )

    require(
        not rule.get("IpRanges")
        and not rule.get("Ipv6Ranges")
        and not rule.get("PrefixListIds"),
        "Only security group based access is allowed"
    )

    require(
        ingress["GroupId"] == "<RDS_SECURITY_GROUP_ID>"
        and rule["UserIdGroupPairs"] == [
            {
                "GroupId": "<ETL_SECURITY_GROUP_ID>",
                "Description":
                    "Allow ZebraMart ETL PostgreSQL access"
            }
        ],
        "Unexpected security group configuration"
    )

    print("Security group rules    : PASS")

    require(
        config["security"]["ssl_mode"] == "verify-full"
        and network["security"]["ssl_mode"] == "verify-full",
        "Full SSL verification required"
    )

    print("SSL configuration       : PASS")

    require(
        config["rds"]["storage_encrypted"] is True
        and network["security"]["encryption_at_rest"] is True
        and network["security"]["encryption_in_transit"] is True,
        "Database encryption required"
    )

    print("Encryption requirements : PASS")

    require(
        network["security"]["credentials"]
        ["store_in_source_code"] is False
        and network["security"]["credentials"]
        ["store_in_git"] is False,
        "Unsafe credential storage"
    )

    print("Credential safety       : PASS")

    require(
        network["deployment"]
        ["company_approval_required"] is True,
        "Company approval required"
    )

    print("Approval requirement    : PASS")

    print("=" * 65)
    print("RDS SECURITY TEMPLATE VALIDATION: SUCCESS")
    print("AWS resources created: 0")
    print("Live AWS validation: NOT PERFORMED")
    print("=" * 65)


if __name__ == "__main__":
    main()