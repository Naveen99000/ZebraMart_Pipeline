import os

from pathlib import Path
from getpass import getpass

import snowflake.connector

from dotenv import load_dotenv


ROOT = Path(__file__).resolve().parent.parent

load_dotenv(ROOT / ".env")


def get_snowflake_connection():

    required_variables = [
        "SNOWFLAKE_ACCOUNT",
        "SNOWFLAKE_USER",
        "SNOWFLAKE_ROLE",
        "SNOWFLAKE_PRIVATE_KEY_FILE",
    ]

    missing = [
        name
        for name in required_variables
        if not os.getenv(name)
    ]

    if missing:

        raise ValueError(
            "Missing Snowflake configuration: "
            + ", ".join(missing)
        )

    passphrase = getpass(
        "Snowflake private key passphrase: "
    )

    return snowflake.connector.connect(
        account=os.getenv("SNOWFLAKE_ACCOUNT"),
        user=os.getenv("SNOWFLAKE_USER"),
        role=os.getenv("SNOWFLAKE_ROLE"),
        private_key_file=os.getenv(
            "SNOWFLAKE_PRIVATE_KEY_FILE"
        ),
        private_key_file_pwd=passphrase,
        authenticator="SNOWFLAKE_JWT",
        warehouse="ZEBRA_WH",
        database="ZEBRA_DB",
        schema="CONTROL",
                login_timeout=30,
        enable_server_session_keep_alive_auto_detection=False,
        session_parameters={
            "TIMEZONE": "UTC",
            "QUERY_TAG": "ZEBRAMART_CDC_RECONCILIATION",
        },
    )