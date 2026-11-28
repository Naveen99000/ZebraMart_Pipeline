-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."INGEST_CUSTOMER_FILE"(VARCHAR, VARCHAR, NUMBER, VARCHAR, NUMBER, VARCHAR)
-- Type: PROCEDURE
-- Reference DDL: review before deployment

CREATE OR REPLACE PROCEDURE ZEBRA_DB.RAW.INGEST_CUSTOMER_FILE("P_FILE_NAME" VARCHAR, "P_FILE_CHECKSUM" VARCHAR, "P_FILE_SIZE_BYTES" NUMBER(38,0), "P_CONTENT_KEY" VARCHAR, "P_EXPECTED_RECORDS" NUMBER(38,0), "P_SOURCE_SYSTEM" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    V_BATCH_ID VARCHAR;
    V_FILE_INGESTION_ID VARCHAR;

    V_DECISION VARCHAR;
    V_COPY_SQL VARCHAR;
    V_ERROR VARCHAR;

    V_RAW_COUNT NUMBER DEFAULT 0;
    V_COMPATIBLE_COUNT NUMBER DEFAULT 0;
    V_INCOMPATIBLE_COUNT NUMBER DEFAULT 0;
    V_SOURCE_COUNT NUMBER DEFAULT 0;
    V_METADATA_ERRORS NUMBER DEFAULT 0;
    V_DISTINCT_ROWS NUMBER DEFAULT 0;

    V_TRANSACTION_OPEN BOOLEAN DEFAULT FALSE;
    V_REGISTERED BOOLEAN DEFAULT FALSE;

    E_RECONCILIATION EXCEPTION (
        -20001,
        ''File ingestion reconciliation failed''
    );

    E_COMPATIBILITY EXCEPTION (
        -20002,
        ''File contains incompatible records''
    );

BEGIN

    -- 1. Validate input parameters

    IF (
        P_FILE_NAME IS NULL
        OR NOT REGEXP_LIKE(
            P_FILE_NAME,
            ''customers_delta/[A-Za-z0-9_-]+[.]csv''
        )
        OR P_FILE_CHECKSUM IS NULL
        OR LENGTH(P_FILE_CHECKSUM) > 128
        OR P_CONTENT_KEY IS NULL
        OR LENGTH(P_CONTENT_KEY) > 128
        OR P_FILE_SIZE_BYTES IS NULL
        OR P_FILE_SIZE_BYTES <= 0
        OR P_EXPECTED_RECORDS IS NULL
        OR P_EXPECTED_RECORDS <= 0
        OR P_SOURCE_SYSTEM IS NULL
        OR LENGTH(P_SOURCE_SYSTEM) > 100
    ) THEN

        RETURN ''REJECTED: Invalid input parameters'';

    END IF;


    -- 2. Check duplicate-file ingestion

    SELECT ZEBRA_DB.CONTROL.CHECK_FILE_INGESTION(
        ''CUSTOMERS'',
        :P_FILE_NAME,
        :P_FILE_CHECKSUM,
        :P_CONTENT_KEY
    )

    INTO :V_DECISION;


    IF (V_DECISION IS DISTINCT FROM ''PROCEED'') THEN

        RETURN V_DECISION;

    END IF;


    -- 3. Generate unique identifiers

    V_BATCH_ID := UUID_STRING();

    V_FILE_INGESTION_ID := UUID_STRING();


    -- 4. Register batch and source file

    BEGIN TRANSACTION;

    V_TRANSACTION_OPEN := TRUE;


    INSERT INTO
    ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL (

        BATCH_ID,
        SOURCE_TABLE,
        SOURCE_SYSTEM,
        INGESTION_MODE,
        INGESTION_STATUS,
        EXPECTED_FILE_COUNT,
        LOADED_FILE_COUNT,
        EXPECTED_RECORD_COUNT,
        INGESTION_STARTED_AT

    )

    VALUES (

        :V_BATCH_ID,
        ''CUSTOMERS'',
        :P_SOURCE_SYSTEM,
        ''INCREMENTAL_DELTA'',
        ''INGESTING'',
        1,
        0,
        :P_EXPECTED_RECORDS,
        CURRENT_TIMESTAMP()

    );


    INSERT INTO
    ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY (

        FILE_INGESTION_ID,
        BATCH_ID,
        SOURCE_TABLE,
        SOURCE_FILE_NAME,
        SOURCE_FILE_CHECKSUM,
        SOURCE_FILE_CONTENT_KEY,
        FILE_SIZE_BYTES,
        INGESTION_STATUS,
        ROWS_LOADED,
        STARTED_AT

    )

    VALUES (

        :V_FILE_INGESTION_ID,
        :V_BATCH_ID,
        ''CUSTOMERS'',
        :P_FILE_NAME,
        :P_FILE_CHECKSUM,
        :P_CONTENT_KEY,
        :P_FILE_SIZE_BYTES,
        ''INGESTING'',
        0,
        CURRENT_TIMESTAMP()

    );


    COMMIT;

    V_TRANSACTION_OPEN := FALSE;

    V_REGISTERED := TRUE;


    -- 5. Start ingestion transaction

    BEGIN TRANSACTION;

    V_TRANSACTION_OPEN := TRUE;


    -- 6. Construct dynamic COPY INTO statement

    V_COPY_SQL :=

        ''COPY INTO ZEBRA_DB.RAW.CUSTOMERS_DELTA_RAW (

            CUSTOMER_ID,
            FIRST_NAME,
            LAST_NAME,
            EMAIL,
            MOBILE,
            CITY,
            SOURCE_VERSION,
            BATCH_ID,
            SOURCE_FILE_NAME,
            SOURCE_FILE_ROW_NUMBER,
            SOURCE_FILE_CONTENT_KEY,
            INGESTED_AT

        )

        FROM (

            SELECT

                T.$1,
                T.$2,
                T.$3,
                T.$4,
                T.$5,
                T.$6,
                T.$7,''

                || CHR(39)
                || V_BATCH_ID
                || CHR(39) ||

                '',

                METADATA$FILENAME,
                METADATA$FILE_ROW_NUMBER,
                METADATA$FILE_CONTENT_KEY,
                METADATA$START_SCAN_TIME

            FROM @ZEBRA_DB.RAW.RAW_STAGE T

        )

        FILES = (''

        || CHR(39)
        || P_FILE_NAME
        || CHR(39) ||

        '')

        FILE_FORMAT = (
            FORMAT_NAME =
            ''''ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT''''
        )

        ON_ERROR = ''''ABORT_STATEMENT''''

        FORCE = FALSE'';


    -- 7. Load staged file into RAW

    EXECUTE IMMEDIATE :V_COPY_SQL;


    -- 8. Generate source record hashes

    UPDATE ZEBRA_DB.RAW.CUSTOMERS_DELTA_RAW

    SET SOURCE_RECORD_HASH = SHA2(

        TO_JSON(

            ARRAY_CONSTRUCT(
                CUSTOMER_ID,
                FIRST_NAME,
                LAST_NAME,
                EMAIL,
                MOBILE,
                CITY
            )

        ),

        256

    )

    WHERE BATCH_ID = :V_BATCH_ID;


    -- 9. Verify RAW ingestion and metadata

    SELECT

        COUNT(*),

        COUNT(DISTINCT SOURCE_FILE_ROW_NUMBER),

        COALESCE(

            COUNT_IF(

                SOURCE_FILE_NAME
                    IS DISTINCT FROM :P_FILE_NAME

                OR SOURCE_FILE_CONTENT_KEY
                    IS DISTINCT FROM :P_CONTENT_KEY

                OR SOURCE_RECORD_HASH IS NULL

                OR SOURCE_FILE_ROW_NUMBER <= 0

            ),

            0

        )

    INTO

        :V_RAW_COUNT,
        :V_DISTINCT_ROWS,
        :V_METADATA_ERRORS

    FROM ZEBRA_DB.RAW.CUSTOMERS_DELTA_RAW

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (

        V_RAW_COUNT <> P_EXPECTED_RECORDS

        OR V_RAW_COUNT <> V_DISTINCT_ROWS

        OR V_METADATA_ERRORS > 0

    ) THEN

        RAISE E_RECONCILIATION;

    END IF;


    -- 10. Update RAW loading status

    UPDATE ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL

    SET

        INGESTION_STATUS = ''RAW_LOADED'',
        LOADED_FILE_COUNT = 1,
        RAW_RECORD_COUNT = :V_RAW_COUNT

    WHERE BATCH_ID = :V_BATCH_ID;


    -- 11. Start compatibility validation

    UPDATE ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL

    SET INGESTION_STATUS = ''VALIDATING''

    WHERE BATCH_ID = :V_BATCH_ID;


    SELECT

        COALESCE(
            COUNT_IF(
                COMPATIBILITY_STATUS = ''COMPATIBLE''
            ),
            0
        ),

        COALESCE(
            COUNT_IF(
                COMPATIBILITY_STATUS = ''INCOMPATIBLE''
            ),
            0
        )

    INTO

        :V_COMPATIBLE_COUNT,
        :V_INCOMPATIBLE_COUNT

    FROM ZEBRA_DB.RAW.CUSTOMERS_DELTA_COMPATIBILITY_VW

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (V_INCOMPATIBLE_COUNT > 0) THEN

        RAISE E_COMPATIBILITY;

    END IF;


    IF (V_COMPATIBLE_COUNT <> V_RAW_COUNT) THEN

        RAISE E_RECONCILIATION;

    END IF;


    -- 12. Transfer compatible records

    INSERT INTO
    ZEBRA_DB.DELTA_WORK.CUSTOMER_DELTA_SOURCE (

        CUSTOMER_ID,
        FIRST_NAME,
        LAST_NAME,
        EMAIL,
        MOBILE,
        CITY,
        BATCH_ID,
        SOURCE_VERSION,
        SOURCE_FILE_NAME,
        SOURCE_FILE_ROW_NUMBER,
        INGESTED_AT

    )

    SELECT

        CUSTOMER_ID,
        FIRST_NAME,
        LAST_NAME,
        EMAIL,
        MOBILE,
        CITY,
        BATCH_ID,
        PARSED_SOURCE_VERSION,
        SOURCE_FILE_NAME,
        SOURCE_FILE_ROW_NUMBER,
        INGESTED_AT

    FROM ZEBRA_DB.RAW.CUSTOMERS_DELTA_COMPATIBILITY_VW

    WHERE BATCH_ID = :V_BATCH_ID

      AND COMPATIBILITY_STATUS = ''COMPATIBLE'';


    -- 13. Reconcile processing source

    SELECT COUNT(*)

    INTO :V_SOURCE_COUNT

    FROM ZEBRA_DB.DELTA_WORK.CUSTOMER_DELTA_SOURCE

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (V_SOURCE_COUNT <> V_RAW_COUNT) THEN

        RAISE E_RECONCILIATION;

    END IF;


    -- 14. Complete file ingestion registry

    UPDATE ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY

    SET

        INGESTION_STATUS = ''SUCCESS'',
        ROWS_LOADED = :V_RAW_COUNT,
        COMPLETED_AT = CURRENT_TIMESTAMP(),
        ERROR_MESSAGE = NULL

    WHERE FILE_INGESTION_ID = :V_FILE_INGESTION_ID;


    -- 15. Mark batch READY for processing

    UPDATE ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL

    SET

        INGESTION_STATUS = ''READY'',
        LOADED_FILE_COUNT = 1,
        RAW_RECORD_COUNT = :V_RAW_COUNT,
        PROCESSING_SOURCE_COUNT = :V_SOURCE_COUNT,
        INGESTION_REJECTION_COUNT = 0,
        INGESTION_COMPLETED_AT = CURRENT_TIMESTAMP(),
        READY_AT = CURRENT_TIMESTAMP(),
        ERROR_MESSAGE = NULL

    WHERE BATCH_ID = :V_BATCH_ID;


    COMMIT;

    V_TRANSACTION_OPEN := FALSE;


    RETURN ''READY: Batch '' || V_BATCH_ID

        || '' | File: '' || P_FILE_NAME

        || '' | RAW records: '' || V_RAW_COUNT

        || '' | Processing records: '' || V_SOURCE_COUNT;


EXCEPTION

    WHEN OTHER THEN

        V_ERROR := SQLERRM;


        IF (V_TRANSACTION_OPEN) THEN

            ROLLBACK;

            V_TRANSACTION_OPEN := FALSE;

        END IF;


        IF (V_REGISTERED) THEN

            BEGIN TRANSACTION;


            UPDATE
            ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY

            SET

                INGESTION_STATUS = ''FAILED'',
                ROWS_LOADED = 0,
                COMPLETED_AT = CURRENT_TIMESTAMP(),
                ERROR_MESSAGE = LEFT(:V_ERROR, 2000)

            WHERE FILE_INGESTION_ID =
                :V_FILE_INGESTION_ID;


            UPDATE
            ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL

            SET

                INGESTION_STATUS = ''FAILED'',
                LOADED_FILE_COUNT = 0,
                RAW_RECORD_COUNT = 0,
                PROCESSING_SOURCE_COUNT = 0,
                INGESTION_REJECTION_COUNT =
                    :V_INCOMPATIBLE_COUNT,
                INGESTION_COMPLETED_AT =
                    CURRENT_TIMESTAMP(),
                READY_AT = NULL,
                ERROR_MESSAGE = LEFT(:V_ERROR, 2000)

            WHERE BATCH_ID = :V_BATCH_ID;


            COMMIT;

        END IF;


        RAISE;

END;
';
