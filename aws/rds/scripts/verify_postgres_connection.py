import os
import sys
from pathlib import Path

from psycopg.rows import dict_row


ROOT = Path(__file__).resolve().parents[3]

sys.path.insert(0, str(ROOT))

from scripts.postgres_connection import (
    get_postgres_connection,
    get_postgres_connection_config,
)


def require(condition, message):

    if not condition:
        raise RuntimeError(message)


def main():

    print("=" * 65)
    print("ZEBRAMART - POSTGRESQL DEPLOYMENT VERIFICATION")
    print("=" * 65)

    config = get_postgres_connection_config()

    target = os.getenv(
        "POSTGRES_DEPLOYMENT_TARGET",
        "LOCAL"
    ).strip().upper()

    print("\n[1] CONNECTION CONFIGURATION")

    print(f"Deployment target : {target}")
    print(f"Host              : {config['host']}")
    print(f"Port              : {config['port']}")
    print(f"Database          : {config['dbname']}")
    print(f"SSL mode          : {config['sslmode']}")

    with get_postgres_connection() as conn:

        conn.read_only = True

        with conn.cursor(row_factory=dict_row) as cur:

            # --------------------------------------
            # Database identity
            # --------------------------------------

            cur.execute("""
                SELECT
                    current_database() AS database_name,
                    current_user AS username,
                    inet_server_addr()::text AS server_address,
                    inet_server_port() AS server_port,
                    current_setting('server_version')
                        AS server_version,
                    current_setting('TimeZone')
                        AS timezone;
            """)

            identity = cur.fetchone()

            print("\n[2] DATABASE IDENTITY")

            for key, value in identity.items():
                print(f"{key:<20}: {value}")

            require(
                identity["database_name"] == config["dbname"],
                "Unexpected database"
            )

            require(
                identity["username"] == config["user"],
                "Unexpected database user"
            )

            require(
                identity["timezone"] == "UTC",
                "Database session timezone must be UTC"
            )

            # --------------------------------------
            # TLS verification
            # --------------------------------------

            cur.execute("""
                SELECT
                    ssl,
                    version,
                    cipher,
                    bits
                FROM pg_stat_ssl
                WHERE pid = pg_backend_pid();
            """)

            tls = cur.fetchone()

            require(
                tls is not None,
                "SSL session information unavailable"
            )

            print("\n[3] TLS VERIFICATION")

            print(f"SSL active       : {tls['ssl']}")
            print(f"TLS version      : {tls['version']}")
            print(f"Cipher           : {tls['cipher']}")
            print(f"Encryption bits  : {tls['bits']}")

            if target == "AWS_RDS":

                require(
                    config["sslmode"] == "verify-full",
                    "AWS requires full certificate verification"
                )

                require(
                    tls["ssl"] is True,
                    "AWS connection must use TLS"
                )

                print("AWS TLS requirement: PASS")

            else:

                print("Local TLS requirement: OPTIONAL")

            # --------------------------------------
            # Schema verification
            # --------------------------------------

            cur.execute("""
                SELECT schema_name
                FROM information_schema.schemata
                WHERE schema_name IN (
                    'source',
                    'cdc',
                    'control'
                )
                ORDER BY schema_name;
            """)

            schemas = {
                row["schema_name"]
                for row in cur.fetchall()
            }

            print("\n[4] REQUIRED SCHEMAS")

            for schema in ["source", "cdc", "control"]:

                available = schema in schemas

                print(
                    f"{schema:<20}: "
                    f"{'PASS' if available else 'FAIL'}"
                )

                require(
                    available,
                    f"Required schema unavailable: {schema}"
                )

            # --------------------------------------
            # Role security verification
            # --------------------------------------

            cur.execute("""
                SELECT
                    rolsuper,
                    rolcreatedb,
                    rolcreaterole,
                    rolreplication,
                    rolbypassrls
                FROM pg_roles
                WHERE rolname = current_user;
            """)

            role = cur.fetchone()

            require(
                role is not None,
                "Role information unavailable"
            )

            print("\n[5] ROLE SECURITY")

            for key, value in role.items():

                print(f"{key:<20}: {value}")

                require(
                    value is False,
                    f"Excessive role privilege: {key}"
                )

            # --------------------------------------
            # Table permissions
            # --------------------------------------

            tables = [
                "customers",
                "restaurants",
                "food_categories",
                "menu_items",
                "menu_item_prices",
            ]

            print("\n[6] SOURCE TABLE PERMISSIONS")

            for table in tables:

                full_name = f"source.{table}"

                cur.execute("""
                    SELECT
                        has_table_privilege(
                            current_user, %s, 'SELECT'
                        ) AS can_read,

                        has_table_privilege(
                            current_user, %s, 'INSERT'
                        ) AS can_insert,

                        has_table_privilege(
                            current_user, %s, 'UPDATE'
                        ) AS can_update,

                        has_table_privilege(
                            current_user, %s, 'DELETE'
                        ) AS can_delete;
                """, (
                    full_name,
                    full_name,
                    full_name,
                    full_name,
                ))

                permissions = cur.fetchone()

                require(
                    permissions["can_read"] is True,
                    f"Missing read permission: {full_name}"
                )

                require(
                    not any([
                        permissions["can_insert"],
                        permissions["can_update"],
                        permissions["can_delete"],
                    ]),
                    f"Unsafe write permission: {full_name}"
                )

                print(f"{table:<20}: PASS")

            # --------------------------------------
            # CDC extraction status
            # --------------------------------------

            cur.execute("""
                SELECT *
                FROM control.entity_extraction_status_vw
                ORDER BY execution_priority;
            """)

            records = cur.fetchall()

            print("\n[7] CDC EXTRACTION STATUS")

            for record in records:

                print(record)

            require(
                len(records) == 5,
                "Expected five CDC entities"
            )

    print("\n" + "=" * 65)
    print("POSTGRESQL DEPLOYMENT VERIFICATION: SUCCESS")

    if target == "LOCAL":

        print("Local PostgreSQL validation: COMPLETED")
        print("Live AWS RDS validation: NOT PERFORMED")

    else:

        print("Configured AWS RDS target validation: COMPLETED")

    print("Database modifications: NONE")
    print("=" * 65)


if __name__ == "__main__":

    try:

        main()

    except Exception as exc:

        print(
            f"\nVERIFICATION FAILED: {exc}",
            file=sys.stderr
        )

        sys.exit(1)