from postgres_connection import get_postgres_connection


def main():

    print("=" * 65)
    print("ZEBRAMART - POSTGRESQL CONNECTION TEST")
    print("=" * 65)

    with get_postgres_connection() as connection:

        with connection.cursor() as cursor:

            # 1. CONNECTION INFORMATION

            cursor.execute("""
                SELECT
                    current_database(),
                    current_user,
                    inet_server_addr(),
                    inet_server_port(),
                    current_setting('server_version'),
                    current_setting('TimeZone');
            """)

            result = cursor.fetchone()

            print("\n[1] CONNECTION INFORMATION")

            print(f"Database       : {result[0]}")
            print(f"Connected user : {result[1]}")
            print(f"Server address : {result[2]}")
            print(f"Server port    : {result[3]}")
            print(f"Server version : {result[4]}")
            print(f"Timezone       : {result[5]}")

            if result[0] != "zebramart_db":
                raise RuntimeError(
                    "Unexpected database connection."
                )

            if result[1] != "zebramart_etl":
                raise RuntimeError(
                    "Unexpected database user."
                )


            # 2. ENTITY EXTRACTION STATUS

            cursor.execute("""
                SELECT
                    entity_name,
                    total_events,
                    acknowledged_events,
                    pending_events
                FROM control.entity_extraction_status_vw
                ORDER BY execution_priority;
            """)

            rows = cursor.fetchall()

            print("\n[2] ENTITY EXTRACTION STATUS")

            print(
                f"{'ENTITY':<20}"
                f"{'TOTAL':>10}"
                f"{'ACK':>10}"
                f"{'PENDING':>10}"
            )

            print("-" * 50)

            for entity, total, ack, pending in rows:

                print(
                    f"{entity:<20}"
                    f"{total:>10}"
                    f"{ack:>10}"
                    f"{pending:>10}"
                )


            # 3. CDC SUMMARY

            cursor.execute("""
                SELECT
                    COUNT(*),
                    COUNT(*) FILTER (
                        WHERE operation = 'INSERT'
                    ),
                    COUNT(*) FILTER (
                        WHERE operation = 'UPDATE'
                    )
                FROM cdc.change_events;
            """)

            total, inserts, updates = cursor.fetchone()

            print("\n[3] CDC SUMMARY")

            print(f"Total events  : {total}")
            print(f"INSERT events : {inserts}")
            print(f"UPDATE events : {updates}")


            # 4. SECURITY VERIFICATION

            cursor.execute("""
                SELECT
                    has_table_privilege(
                        current_user,
                        'source.customers',
                        'SELECT'
                    ),
                    has_table_privilege(
                        current_user,
                        'source.customers',
                        'UPDATE'
                    ),
                    has_table_privilege(
                        current_user,
                        'cdc.change_events',
                        'SELECT'
                    );
            """)

            can_read, can_update, can_read_cdc = (
                cursor.fetchone()
            )

            print("\n[4] SECURITY VERIFICATION")

            print(f"Source read   : {can_read}")
            print(f"Source update : {can_update}")
            print(f"CDC read      : {can_read_cdc}")

            if not (
                can_read
                and not can_update
                and can_read_cdc
            ):
                raise RuntimeError(
                    "Unexpected ETL permissions."
                )

    print("\n" + "=" * 65)
    print("POSTGRESQL CONNECTION TEST: SUCCESS")
    print("=" * 65)


if __name__ == "__main__":
    main()