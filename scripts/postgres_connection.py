import os
from pathlib import Path

import psycopg
from dotenv import load_dotenv


ROOT = Path(__file__).resolve().parents[1]

load_dotenv(ROOT / ".env")


VALID_SSL_MODES = {
    "disable",
    "allow",
    "prefer",
    "require",
    "verify-ca",
    "verify-full",
}


def require(condition, message):

    if not condition:
        raise RuntimeError(message)


def get_postgres_connection_config():

    required_variables = [
        "POSTGRES_HOST",
        "POSTGRES_PORT",
        "POSTGRES_DATABASE",
        "POSTGRES_USER",
        "POSTGRES_PASSWORD",
    ]

    missing_variables = [
        name
        for name in required_variables
        if not os.getenv(name)
    ]

    require(
        not missing_variables,
        "Missing PostgreSQL environment variables: "
        + ", ".join(missing_variables)
    )

    deployment_target = os.getenv(
        "POSTGRES_DEPLOYMENT_TARGET",
        "LOCAL"
    ).strip().upper()

    require(
        deployment_target in {"LOCAL", "AWS_RDS"},
        "Unsupported PostgreSQL deployment target"
    )

    sslmode = os.getenv(
        "POSTGRES_SSLMODE",
        "prefer"
    ).strip().lower()

    require(
        sslmode in VALID_SSL_MODES,
        f"Invalid PostgreSQL SSL mode: {sslmode}"
    )

    try:

        port = int(os.getenv("POSTGRES_PORT"))

        connect_timeout = int(
            os.getenv(
                "POSTGRES_CONNECT_TIMEOUT",
                "10"
            )
        )

    except ValueError as exc:

        raise RuntimeError(
            "PostgreSQL port and timeout must be integers"
        ) from exc

    require(
        1 <= port <= 65535,
        "Invalid PostgreSQL port"
    )

    require(
        connect_timeout > 0,
        "Connection timeout must be positive"
    )

    host = os.getenv("POSTGRES_HOST").strip()

    require(
        bool(host),
        "PostgreSQL hostname cannot be empty"
    )

    sslrootcert = os.getenv(
        "POSTGRES_SSLROOTCERT",
        ""
    ).strip()

    if deployment_target == "AWS_RDS":

        require(
            sslmode == "verify-full",
            "AWS RDS requires sslmode=verify-full"
        )

        require(
            host.lower() not in {
                "localhost",
                "127.0.0.1",
                "::1"
            },
            "AWS RDS requires a remote database hostname"
        )

        require(
            bool(sslrootcert),
            "AWS RDS CA certificate is required"
        )

    if sslmode in {"verify-ca", "verify-full"}:

        require(
            bool(sslrootcert),
            "Certificate verification requires a CA file"
        )

    config = {
        "host": host,
        "port": port,
        "dbname": os.getenv("POSTGRES_DATABASE"),
        "user": os.getenv("POSTGRES_USER"),
        "password": os.getenv("POSTGRES_PASSWORD"),
        "sslmode": sslmode,
        "connect_timeout": connect_timeout,
        "application_name": "ZebraMart_ETL",
        "options": "-c timezone=UTC",
    }

    if sslrootcert:

        certificate_path = Path(
            sslrootcert
        ).expanduser()

        if not certificate_path.is_absolute():

            certificate_path = (
                ROOT / certificate_path
            )

        certificate_path = certificate_path.resolve()

        require(
            certificate_path.is_file(),
            "PostgreSQL CA certificate file not found"
        )

        config["sslrootcert"] = str(
            certificate_path
        )

    return config


def get_postgres_connection():

    config = get_postgres_connection_config()

    return psycopg.connect(**config)