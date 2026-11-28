-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."PROMOTE_CUSTOMER_SNOWPIPE_FILE"(VARCHAR, VARCHAR, NUMBER, VARCHAR, NUMBER)
-- Type: PROCEDURE
-- Reference DDL: review before deployment

CREATE OR REPLACE PROCEDURE ZEBRA_DB.RAW.PROMOTE_CUSTOMER_SNOWPIPE_FILE("P_FILE_NAME" VARCHAR, "P_FILE_CHECKSUM" VARCHAR, "P_FILE_SIZE_BYTES" NUMBER(38,0), "P_CONTENT_KEY" VARCHAR, "P_EXPECTED_RECORDS" NUMBER(38,0))
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    V_BATCH_ID VARCHAR;
    V_FILE_INGESTION_ID VARCHAR;
    V_DECISION VARCHAR;
    V_BASE_FILE_NAME VARCHAR;

    V_LANDING_COUNT NUMBER DEFAULT 0;
    V_UNIQUE_ROWS NUMBER DEFAULT 0;
    V_INVALID_ROWS NUMBER DEFAULT 0;
    V_CONTENT_KEY_COUNT NUMBER DEFAULT 0;
    V_HISTORY_COUNT NUMBER DEFAULT 0;

    V_RAW_COUNT NUMBER DEFAULT 0;
    V_COMPATIBLE_COUNT NUMBER DEFAULT 0;
    V_INCOMPATIBLE_COUNT NUMBER DEFAULT 0;
    V_SOURCE_COUNT NUMBER DEFAULT 0;

    V_REGISTERED BOOLEAN DEFAULT FALSE;
    V_TRANSACTION_OPEN BOOLEAN DEFAULT FALSE;
    V_ERROR_MESSAGE VARCHAR;

    E_INVALID_INPUT EXCEPTION (
        -20101,
        ''Invalid Snowpipe promotion metadata''
    );

    E_LANDING_RECONCILIATION EXCEPTION (
        -20102,
        ''Snowpipe landing reconciliation failed''
    );

    E_LOAD_HISTORY EXCEPTION (
        -20103,
        ''Successful Snowpipe load history not found''
    );

    E_DUPLICATE_REVIEW EXCEPTION (
        -20104,
        ''File requires manual ingestion review''
    );

    E_RAW_RECONCILIATION EXCEPTION (
        -20105,
        ''RAW promotion reconciliation failed''
    );

    E_COMPATIBILITY EXCEPTION (
        -20106,
        ''Snowpipe file contains incompatible records''
    );

    E_SOURCE_RECONCILIATION EXCEPTION (
        -20107,
        ''Processing source reconciliation failed''
    );

BEGIN

    -- 1. Validate input parameters

    IF (
        P_FILE_NAME IS NULL
        OR NOT REGEXP_LIKE(
            P_FILE_NAME,
            ''customers_delta/customers_delta_[A-Za-z0-9_-]+[.]csv''
        )
        OR P_FILE_CHECKSUM IS NULL
        OR TRIM(P_FILE_CHECKSUM) = ''''
        OR P_CONTENT_KEY IS NULL
        OR TRIM(P_CONTENT_KEY) = ''''
        OR P_FILE_SIZE_BYTES IS NULL
        OR P_FILE_SIZE_BYTES <= 0
        OR P_EXPECTED_RECORDS IS NULL
        OR P_EXPECTED_RECORDS <= 0
        OR P_EXPECTED_RECORDS <> TRUNC(P_EXPECTED_RECORDS)
    ) THEN

        RAISE E_INVALID_INPUT;

    END IF;


    V_BASE_FILE_NAME := SPLIT_PART(
        P_FILE_NAME, ''/'', -1
    );


    -- 2. Reuse existing duplicate prevention logic

    SELECT ZEBRA_DB.CONTROL.CHECK_FILE_INGESTION(
        ''CUSTOMERS'',
        :P_FILE_NAME,
        :P_FILE_CHECKSUM,
        :P_CONTENT_KEY
    )
    INTO :V_DECISION;


    IF (
        V_DECISION IN (
            ''SKIP_DUPLICATE_FILE'',
            ''SKIP_DUPLICATE_CONTENT''
        )
    ) THEN

        RETURN V_DECISION
            || '' | File: ''
            || P_FILE_NAME;

    END IF;


    IF (
        V_DECISION IS NULL
        OR V_DECISION <> ''PROCEED''
    ) THEN

        RAISE E_DUPLICATE_REVIEW;

    END IF;


    -- 3. Validate landed file records

    SELECT

        COUNT(*),

        COUNT(DISTINCT SOURCE_FILE_ROW_NUMBER),

        COALESCE(
            SUM(
                IFF(
                    SOURCE_FILE_ROW_NUMBER IS NULL
                    OR SOURCE_FILE_ROW_NUMBER <= 0
                    OR SOURCE_FILE_CONTENT_KEY
                        IS DISTINCT FROM :P_CONTENT_KEY,
                    1,
                    0
                )
            ),
            0
        ),

        COUNT(DISTINCT SOURCE_FILE_CONTENT_KEY)

    INTO
        :V_LANDING_COUNT,
        :V_UNIQUE_ROWS,
        :V_INVALID_ROWS,
        :V_CONTENT_KEY_COUNT

    FROM ZEBRA_DB.RAW.CUSTOMERS_SNOWPIPE_LANDING

    WHERE SOURCE_FILE_NAME = :P_FILE_NAME;


    IF (
        V_LANDING_COUNT <> P_EXPECTED_RECORDS
        OR V_UNIQUE_ROWS <> P_EXPECTED_RECORDS
        OR V_INVALID_ROWS <> 0
        OR V_CONTENT_KEY_COUNT <> 1
    ) THEN

        RAISE E_LANDING_RECONCILIATION;

    END IF;


    -- 4. Verify successful Snowpipe load history

    SELECT COUNT(*)

    INTO :V_HISTORY_COUNT

    FROM TABLE(
        ZEBRA_DB.INFORMATION_SCHEMA.COPY_HISTORY(
            TABLE_NAME =>
                ''ZEBRA_DB.RAW.CUSTOMERS_SNOWPIPE_LANDING'',
            START_TIME =>
                DATEADD(''DAY'', -14, CURRENT_TIMESTAMP())
        )
    )

    WHERE FILE_NAME = :V_BASE_FILE_NAME
      AND PIPE_NAME = ''CUSTOMERS_SNOWPIPE''
      AND PIPE_SCHEMA_NAME = ''RAW''
      AND PIPE_CATALOG_NAME = ''ZEBRA_DB''
      AND UPPER(STATUS) = ''LOADED''
      AND ROW_COUNT = :P_EXPECTED_RECORDS
      AND ROW_PARSED = :P_EXPECTED_RECORDS
      AND FILE_SIZE = :P_FILE_SIZE_BYTES
      AND ERROR_COUNT = 0;


    IF (V_HISTORY_COUNT <> 1) THEN

        RAISE E_LOAD_HISTORY;

    END IF;


    -- 5. Generate batch identifiers

    V_BATCH_ID := UUID_STRING();

    V_FILE_INGESTION_ID := UUID_STRING();


    -- 6. Register batch and file

    BEGIN TRANSACTION;

    V_TRANSACTION_OPEN := TRUE;


    INSERT INTO
        ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL
    (
        BATCH_ID,
        SOURCE_TABLE,
        SOURCE_SYSTEM,
        INGESTION_MODE,
        INGESTION_STATUS,
        EXPECTED_FILE_COUNT,
        LOADED_FILE_COUNT,
        EXPECTED_RECORD_COUNT,
        RAW_RECORD_COUNT,
        PROCESSING_SOURCE_COUNT,
        INGESTION_REJECTION_COUNT,
        REGISTERED_AT,
        INGESTION_STARTED_AT
    )
    VALUES
    (
        :V_BATCH_ID,
        ''CUSTOMERS'',
        ''SNOWPIPE_INTERNAL_STAGE'',
        ''INCREMENTAL_DELTA'',
        ''INGESTING'',
        1,
        0,
        :P_EXPECTED_RECORDS,
        0,
        0,
        0,
        CURRENT_TIMESTAMP(),
        CURRENT_TIMESTAMP()
    );


    INSERT INTO
        ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY
    (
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
    VALUES
    (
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


    -- 7. Begin atomic promotion transaction

    BEGIN TRANSACTION;

    V_TRANSACTION_OPEN := TRUE;


    -- 8. Promote Snowpipe landing into common RAW

    INSERT INTO
        ZEBRA_DB.RAW.CUSTOMERS_DELTA_RAW
    (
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
        SOURCE_RECORD_HASH,
        INGESTED_AT
    )

    SELECT
        CUSTOMER_ID,
        FIRST_NAME,
        LAST_NAME,
        EMAIL,
        MOBILE,
        CITY,
        SOURCE_VERSION,

        :V_BATCH_ID,

        SOURCE_FILE_NAME,
        SOURCE_FILE_ROW_NUMBER,
        SOURCE_FILE_CONTENT_KEY,

        SHA2(
            TO_JSON(
                ARRAY_CONSTRUCT(
                    CUSTOMER_ID,
                    FIRST_NAME,
                    LAST_NAME,
                    EMAIL,
                    MOBILE,
                    CITY,
                    SOURCE_VERSION
                )
            ),
            256
        ),

        INGESTED_AT::TIMESTAMP_NTZ

    FROM ZEBRA_DB.RAW.CUSTOMERS_SNOWPIPE_LANDING

    WHERE SOURCE_FILE_NAME = :P_FILE_NAME
      AND SOURCE_FILE_CONTENT_KEY = :P_CONTENT_KEY;


    V_RAW_COUNT := SQLROWCOUNT;


    IF (V_RAW_COUNT <> P_EXPECTED_RECORDS) THEN

        RAISE E_RAW_RECONCILIATION;

    END IF;


    -- 9. Execute existing compatibility validation

    SELECT

        COALESCE(
            SUM(
                IFF(
                    COMPATIBILITY_STATUS = ''COMPATIBLE'',
                    1,
                    0
                )
            ),
            0
        ),

        COALESCE(
            SUM(
                IFF(
                    COMPATIBILITY_STATUS
                        IS DISTINCT FROM ''COMPATIBLE'',
                    1,
                    0
                )
            ),
            0
        )

    INTO
        :V_COMPATIBLE_COUNT,
        :V_INCOMPATIBLE_COUNT

    FROM ZEBRA_DB.RAW.CUSTOMERS_DELTA_COMPATIBILITY_VW

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (
        V_COMPATIBLE_COUNT <> P_EXPECTED_RECORDS
        OR V_INCOMPATIBLE_COUNT <> 0
    ) THEN

        RAISE E_COMPATIBILITY;

    END IF;


    -- 10. Populate existing processing source

    INSERT INTO
        ZEBRA_DB.DELTA_WORK.CUSTOMER_DELTA_SOURCE
    (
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


    V_SOURCE_COUNT := SQLROWCOUNT;


    IF (V_SOURCE_COUNT <> P_EXPECTED_RECORDS) THEN

        RAISE E_SOURCE_RECONCILIATION;

    END IF;


    -- 11. Mark file ingestion successful

    UPDATE ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY

    SET
        INGESTION_STATUS = ''SUCCESS'',
        ROWS_LOADED = :V_RAW_COUNT,
        COMPLETED_AT = CURRENT_TIMESTAMP(),
        ERROR_MESSAGE = NULL

    WHERE FILE_INGESTION_ID = :V_FILE_INGESTION_ID;


    -- 12. Mark batch ready for unified orchestration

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


    RETURN
        ''SUCCESS: Snowpipe promotion completed''
        || '' | Batch ID: '' || V_BATCH_ID
        || '' | RAW records: '' || V_RAW_COUNT
        || '' | Compatible records: '' || V_COMPATIBLE_COUNT
        || '' | Processing source records: '' || V_SOURCE_COUNT
        || '' | Batch status: READY'';


EXCEPTION

    WHEN OTHER THEN

        V_ERROR_MESSAGE := LEFT(SQLERRM, 2000);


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
                ERROR_MESSAGE = :V_ERROR_MESSAGE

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
                ERROR_MESSAGE = :V_ERROR_MESSAGE

            WHERE BATCH_ID = :V_BATCH_ID;


            COMMIT;

        END IF;


        RAISE;

END;
';
