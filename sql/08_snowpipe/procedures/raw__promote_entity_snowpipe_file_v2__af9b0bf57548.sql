-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."PROMOTE_ENTITY_SNOWPIPE_FILE_V2"(VARCHAR, VARCHAR, VARCHAR, VARCHAR, NUMBER, VARCHAR, NUMBER)
-- Type: PROCEDURE
-- Reference DDL: review before deployment

CREATE OR REPLACE PROCEDURE ZEBRA_DB.RAW.PROMOTE_ENTITY_SNOWPIPE_FILE_V2("P_SOURCE_TABLE" VARCHAR, "P_INGESTION_CHANNEL" VARCHAR, "P_FILE_NAME" VARCHAR, "P_FILE_CHECKSUM" VARCHAR, "P_FILE_SIZE_BYTES" NUMBER(38,0), "P_CONTENT_KEY" VARCHAR, "P_EXPECTED_RECORDS" NUMBER(38,0))
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    -- Configuration variables

    V_ENTITY VARCHAR;
    V_CHANNEL VARCHAR;
    V_LANDING VARCHAR;
    V_PIPE VARCHAR;
    V_CHANNEL_STAGE VARCHAR;
    V_PIPE_SHORT VARCHAR;
    V_SOURCE_SYSTEM VARCHAR;
    V_BASE_FILE VARCHAR;
    V_HISTORY_COUNT NUMBER;
    V_HISTORY RESULTSET;
    V_CHANNEL_COUNT NUMBER;

    V_CONFIG_COUNT NUMBER DEFAULT 0;

    V_STAGE VARCHAR;
    V_DIRECTORY VARCHAR;
    V_FILE_FORMAT VARCHAR;

    V_RAW_TABLE VARCHAR;
    V_COMPATIBILITY_VIEW VARCHAR;
    V_PROCESSING_TABLE VARCHAR;

    V_BUSINESS_COLUMNS ARRAY;
    V_COLUMN_COUNT NUMBER;
    V_FILE_COLUMN_COUNT NUMBER;

    V_COLUMN_NAME VARCHAR;
    V_COLUMN_LIST VARCHAR DEFAULT '''';
    V_POSITION_LIST VARCHAR DEFAULT '''';

    V_FILE_PATTERN VARCHAR;

    -- Batch variables

    V_BATCH_ID VARCHAR;
    V_FILE_INGESTION_ID VARCHAR;

    V_DECISION VARCHAR;
    V_RETRY_ID VARCHAR;
    V_FAILED_BATCH_ID VARCHAR;
    V_RETRY_COUNT NUMBER DEFAULT 0;
    V_RETAINED_COUNT NUMBER DEFAULT 0;
    V_CONSUMED_COUNT NUMBER DEFAULT 0;
    V_STEP VARCHAR DEFAULT ''INPUT_VALIDATION'';
    V_SQL VARCHAR;
    V_ERROR VARCHAR;

    -- Reconciliation variables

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

    -- 1. Normalize source entity

    V_ENTITY := UPPER(TRIM(P_SOURCE_TABLE));
    V_CHANNEL := UPPER(TRIM(P_INGESTION_CHANNEL));


    -- 2. Validate common input parameters

    IF (

        V_ENTITY IS NULL

        OR V_ENTITY NOT IN (
            ''CUSTOMERS'',
            ''RESTAURANTS'',
            ''FOOD_CATEGORIES'',
            ''MENU_ITEMS'',
            ''MENU_ITEM_PRICES''
        )

        OR NULLIF(TRIM(P_FILE_NAME), '''') IS NULL

        OR NULLIF(TRIM(P_FILE_CHECKSUM), '''') IS NULL

        OR LENGTH(P_FILE_CHECKSUM) > 128

        OR NULLIF(TRIM(P_CONTENT_KEY), '''') IS NULL

        OR LENGTH(P_CONTENT_KEY) > 128

        OR P_FILE_SIZE_BYTES IS NULL

        OR P_FILE_SIZE_BYTES <= 0

        OR P_EXPECTED_RECORDS IS NULL

        OR P_EXPECTED_RECORDS <= 0

        OR V_CHANNEL IS NULL
        OR V_CHANNEL NOT IN (''INTERNAL_REST'', ''AWS_S3'')
        OR LENGTH(P_FILE_NAME) > 500

    ) THEN

        RETURN ''REJECTED: Invalid input parameters'';

    END IF;


    -- 3. Verify configuration uniqueness

    SELECT COUNT(*)

    INTO :V_CONFIG_COUNT

    FROM ZEBRA_DB.CONTROL.SOURCE_INGESTION_CONFIG

    WHERE SOURCE_TABLE = :V_ENTITY;


    IF (V_CONFIG_COUNT <> 1) THEN

        RETURN ''REJECTED: Missing or duplicate configuration'';

    END IF;


    -- 4. Verify configuration is enabled

    SELECT COUNT(*)

    INTO :V_CONFIG_COUNT

    FROM ZEBRA_DB.CONTROL.SOURCE_INGESTION_CONFIG

    WHERE SOURCE_TABLE = :V_ENTITY

      AND IS_ACTIVE = TRUE;


    IF (V_CONFIG_COUNT <> 1) THEN

        RETURN ''REJECTED: Ingestion configuration is inactive'';

    END IF;


    -- 5. Retrieve ingestion configuration

    SELECT

        STAGE_NAME,
        STAGE_DIRECTORY,
        FILE_FORMAT_NAME,

        RAW_TARGET_TABLE,
        COMPATIBILITY_VIEW,
        PROCESSING_SOURCE_TABLE,

        BUSINESS_COLUMNS,
        BUSINESS_COLUMN_COUNT,
        EXPECTED_FILE_COLUMN_COUNT

    INTO

        :V_STAGE,
        :V_DIRECTORY,
        :V_FILE_FORMAT,

        :V_RAW_TABLE,
        :V_COMPATIBILITY_VIEW,
        :V_PROCESSING_TABLE,

        :V_BUSINESS_COLUMNS,
        :V_COLUMN_COUNT,
        :V_FILE_COLUMN_COUNT

    FROM ZEBRA_DB.CONTROL.SOURCE_INGESTION_CONFIG

    WHERE SOURCE_TABLE = :V_ENTITY;


    -- 6. Validate common configuration

    IF (

        V_STAGE IS DISTINCT FROM
            ''ZEBRA_DB.RAW.RAW_STAGE''

        OR V_FILE_FORMAT IS DISTINCT FROM
            ''ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT''

        OR V_COLUMN_COUNT <= 0

        OR ARRAY_SIZE(V_BUSINESS_COLUMNS)
            <> V_COLUMN_COUNT

        OR V_FILE_COLUMN_COUNT
            <> V_COLUMN_COUNT + 1

    ) THEN

        RETURN ''REJECTED: Invalid ingestion configuration'';

    END IF;


    -- 7. Validate trusted entity-specific objects

    IF (V_ENTITY = ''CUSTOMERS'') THEN

        IF (

            V_DIRECTORY IS DISTINCT FROM
                ''customers_delta''

            OR V_RAW_TABLE IS DISTINCT FROM
                ''ZEBRA_DB.RAW.CUSTOMERS_DELTA_RAW''

            OR V_COMPATIBILITY_VIEW IS DISTINCT FROM
                ''ZEBRA_DB.RAW.CUSTOMERS_DELTA_COMPATIBILITY_VW''

            OR V_PROCESSING_TABLE IS DISTINCT FROM
                ''ZEBRA_DB.DELTA_WORK.CUSTOMER_DELTA_SOURCE''

            OR TO_JSON(V_BUSINESS_COLUMNS)
                IS DISTINCT FROM
                TO_JSON(ARRAY_CONSTRUCT(

                    ''CUSTOMER_ID'',
                    ''FIRST_NAME'',
                    ''LAST_NAME'',
                    ''EMAIL'',
                    ''MOBILE'',
                    ''CITY''

                ))

        ) THEN

            RETURN ''REJECTED: Untrusted customer configuration'';

        END IF;

    ELSEIF (V_ENTITY = ''RESTAURANTS'') THEN

        IF (

            V_DIRECTORY IS DISTINCT FROM
                ''restaurants_delta''

            OR V_RAW_TABLE IS DISTINCT FROM
                ''ZEBRA_DB.RAW.RESTAURANTS_DELTA_RAW''

            OR V_COMPATIBILITY_VIEW IS DISTINCT FROM
                ''ZEBRA_DB.RAW.RESTAURANTS_DELTA_COMPATIBILITY_VW''

            OR V_PROCESSING_TABLE IS DISTINCT FROM
                ''ZEBRA_DB.DELTA_WORK.RESTAURANT_DELTA_SOURCE''

            OR TO_JSON(V_BUSINESS_COLUMNS)
                IS DISTINCT FROM
                TO_JSON(ARRAY_CONSTRUCT(

                    ''RESTAURANT_ID'',
                    ''RESTAURANT_NAME'',
                    ''OWNER_NAME'',
                    ''EMAIL'',
                    ''CITY'',
                    ''RESTAURANT_STATUS''

                ))

        ) THEN

            RETURN ''REJECTED: Untrusted restaurant configuration'';

        END IF;

    ELSEIF (V_ENTITY = ''FOOD_CATEGORIES'') THEN
        IF (
            V_DIRECTORY IS DISTINCT FROM ''food_categories_delta''
            OR V_RAW_TABLE IS DISTINCT FROM ''ZEBRA_DB.RAW.FOOD_CATEGORIES_DELTA_RAW''
            OR V_COMPATIBILITY_VIEW IS DISTINCT FROM ''ZEBRA_DB.RAW.FOOD_CATEGORIES_DELTA_COMPATIBILITY_VW''
            OR V_PROCESSING_TABLE IS DISTINCT FROM ''ZEBRA_DB.DELTA_WORK.FOOD_CATEGORY_DELTA_SOURCE''
            OR TO_JSON(V_BUSINESS_COLUMNS) IS DISTINCT FROM
                TO_JSON(ARRAY_CONSTRUCT(''CATEGORY_ID'', ''CATEGORY_NAME'',
                    ''CATEGORY_DESCRIPTION'', ''CATEGORY_STATUS''))
        ) THEN
            RETURN ''REJECTED: Untrusted food category configuration'';
        END IF;
    ELSEIF (V_ENTITY = ''MENU_ITEMS'') THEN
        IF (
            V_DIRECTORY IS DISTINCT FROM ''menu_items_delta''
            OR V_RAW_TABLE IS DISTINCT FROM ''ZEBRA_DB.RAW.MENU_ITEMS_DELTA_RAW''
            OR V_COMPATIBILITY_VIEW IS DISTINCT FROM ''ZEBRA_DB.RAW.MENU_ITEMS_DELTA_COMPATIBILITY_VW''
            OR V_PROCESSING_TABLE IS DISTINCT FROM ''ZEBRA_DB.DELTA_WORK.MENU_ITEM_DELTA_SOURCE''
            OR TO_JSON(V_BUSINESS_COLUMNS) IS DISTINCT FROM
                TO_JSON(ARRAY_CONSTRUCT(''MENU_ITEM_ID'', ''RESTAURANT_ID'',
                    ''CATEGORY_ID'', ''ITEM_NAME'', ''FOOD_TYPE'', ''ITEM_STATUS''))
        ) THEN
            RETURN ''REJECTED: Untrusted menu item configuration'';
        END IF;
    ELSEIF (V_ENTITY = ''MENU_ITEM_PRICES'') THEN
        IF (
            V_DIRECTORY IS DISTINCT FROM ''menu_item_prices_delta''
            OR V_RAW_TABLE IS DISTINCT FROM ''ZEBRA_DB.RAW.MENU_ITEM_PRICES_DELTA_RAW''
            OR V_COMPATIBILITY_VIEW IS DISTINCT FROM ''ZEBRA_DB.RAW.MENU_ITEM_PRICES_DELTA_COMPATIBILITY_VW''
            OR V_PROCESSING_TABLE IS DISTINCT FROM ''ZEBRA_DB.DELTA_WORK.MENU_ITEM_PRICE_DELTA_SOURCE''
            OR TO_JSON(V_BUSINESS_COLUMNS) IS DISTINCT FROM
                TO_JSON(ARRAY_CONSTRUCT(''PRICE_ID'', ''MENU_ITEM_ID'',
                    ''PRICE_AMOUNT'', ''CURRENCY_CODE'', ''EFFECTIVE_FROM'', ''IS_CURRENT''))
        ) THEN
            RETURN ''REJECTED: Untrusted menu item price configuration'';
        END IF;
    END IF;


    -- 8. Validate file path

    V_FILE_PATTERN :=

        V_DIRECTORY || ''/'' || LOWER(V_ENTITY) || ''_delta_[A-Za-z0-9_-]+[.]csv'';


    IF (

        NOT REGEXP_LIKE(
            P_FILE_NAME,
            V_FILE_PATTERN
        )

    ) THEN

        RETURN ''REJECTED: Invalid entity file path'';

    END IF;


    -- Derive trusted object names independently of configuration rows.
    IF (V_CHANNEL = ''INTERNAL_REST'') THEN
        V_CHANNEL_STAGE := ''ZEBRA_DB.RAW.SNOWPIPE_STAGE'';
        V_LANDING := ''ZEBRA_DB.RAW.'' || V_ENTITY || ''_SNOWPIPE_LANDING'';
        V_PIPE_SHORT := V_ENTITY || ''_SNOWPIPE'';
        V_SOURCE_SYSTEM := ''SNOWPIPE_INTERNAL_STAGE'';
    ELSE
        V_CHANNEL_STAGE := ''ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE'';
        V_LANDING := ''ZEBRA_DB.RAW.'' || V_ENTITY || ''_S3_LANDING'';
        V_PIPE_SHORT := V_ENTITY || ''_S3_SNOWPIPE'';
        V_SOURCE_SYSTEM := ''SNOWPIPE_AWS_S3'';
    END IF;
    V_PIPE := ''ZEBRA_DB.RAW.'' || V_PIPE_SHORT;

    -- Validate channel against trusted objects.
    SELECT COUNT(*) INTO :V_CHANNEL_COUNT
    FROM ZEBRA_DB.CONTROL.SNOWPIPE_INGESTION_CONFIG
    WHERE SOURCE_TABLE = :V_ENTITY AND INGESTION_CHANNEL = :V_CHANNEL;
    IF (V_CHANNEL_COUNT <> 1) THEN
        RETURN ''REJECTED: Missing or duplicate channel configuration'';
    END IF;
    SELECT COUNT(*) INTO :V_CHANNEL_COUNT
    FROM ZEBRA_DB.CONTROL.SNOWPIPE_INGESTION_CONFIG
    WHERE SOURCE_TABLE = :V_ENTITY AND INGESTION_CHANNEL = :V_CHANNEL
      AND IS_ACTIVE = TRUE
      AND STAGE_NAME = :V_CHANNEL_STAGE
      AND STAGE_DIRECTORY = :V_DIRECTORY
      AND PIPE_NAME = :V_PIPE
      AND LANDING_TABLE = :V_LANDING;
    IF (V_CHANNEL_COUNT <> 1) THEN
        RETURN ''REJECTED: Untrusted or inactive channel'';
    END IF;
    -- Independent safety gate: configuration activation alone cannot enable AWS.
    IF (V_CHANNEL = ''AWS_S3'') THEN
        RETURN ''REJECTED: AWS metadata contract not yet certified'';
    END IF;
    V_BASE_FILE := SPLIT_PART(P_FILE_NAME, ''/'', -1);

    -- 9. Check duplicate-file ingestion

    SELECT ZEBRA_DB.CONTROL.CHECK_FILE_INGESTION(

        :V_ENTITY,
        :P_FILE_NAME,
        :P_FILE_CHECKSUM,
        :P_CONTENT_KEY

    )

    INTO :V_DECISION;


    IF (V_DECISION = ''REVIEW_PREVIOUS_ATTEMPT'') THEN
        SELECT COUNT(*), MAX(A.RETRY_ID), MAX(A.FAILED_BATCH_ID)
        INTO :V_RETRY_COUNT, :V_RETRY_ID, :V_FAILED_BATCH_ID
        FROM ZEBRA_DB.CONTROL.FILE_RETRY_AUTHORIZATION A
        JOIN ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY F
          ON F.BATCH_ID = A.FAILED_BATCH_ID
         AND F.SOURCE_TABLE = A.SOURCE_TABLE
         AND F.SOURCE_FILE_NAME = A.SOURCE_FILE_NAME
         AND F.SOURCE_FILE_CHECKSUM = A.APPROVED_CHECKSUM
        JOIN ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL B
          ON B.BATCH_ID = A.FAILED_BATCH_ID
         AND B.SOURCE_TABLE = A.SOURCE_TABLE
        WHERE A.SOURCE_TABLE = :V_ENTITY
          AND A.SOURCE_FILE_NAME = :P_FILE_NAME
          AND A.APPROVED_CHECKSUM = :P_FILE_CHECKSUM
          AND A.APPROVED_CONTENT_KEY = :P_CONTENT_KEY
          AND A.RETRY_STATUS = ''APPROVED''
          AND F.INGESTION_STATUS = ''FAILED''
          AND B.INGESTION_STATUS = ''FAILED''
          AND B.RAW_RECORD_COUNT = 0
          AND B.PROCESSING_SOURCE_COUNT = 0
          AND NOT EXISTS (
              SELECT 1 FROM ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY X
              WHERE X.SOURCE_TABLE = A.SOURCE_TABLE
                AND X.SOURCE_FILE_NAME = A.SOURCE_FILE_NAME
                AND X.INGESTION_STATUS IS DISTINCT FROM ''FAILED''
          );
        IF (V_RETRY_COUNT <> 1) THEN
            RETURN ''REJECTED: Retry authorization missing or ambiguous'';
        END IF;
        SELECT COUNT(*) INTO :V_RETAINED_COUNT
        FROM IDENTIFIER(:V_RAW_TABLE)
        WHERE BATCH_ID = :V_FAILED_BATCH_ID;
        IF (V_RETAINED_COUNT <> 0) THEN
            RETURN ''REJECTED: Failed batch retains RAW records'';
        END IF;
        SELECT COUNT(*) INTO :V_RETAINED_COUNT
        FROM IDENTIFIER(:V_PROCESSING_TABLE)
        WHERE BATCH_ID = :V_FAILED_BATCH_ID;
        IF (V_RETAINED_COUNT <> 0) THEN
            RETURN ''REJECTED: Failed batch retains processing records'';
        END IF;
    ELSEIF (V_DECISION IS DISTINCT FROM ''PROCEED'') THEN
        RETURN V_DECISION;
    END IF;


    -- Reconcile landing rows before registering or consuming retry approval.
    SELECT COUNT(*), COUNT(DISTINCT SOURCE_FILE_ROW_NUMBER),
        COALESCE(COUNT_IF(SOURCE_FILE_ROW_NUMBER <= 0 OR
            SOURCE_FILE_CONTENT_KEY IS DISTINCT FROM :P_CONTENT_KEY), 0)
    INTO :V_RAW_COUNT, :V_DISTINCT_ROWS, :V_METADATA_ERRORS
    FROM IDENTIFIER(:V_LANDING)
    WHERE SOURCE_FILE_NAME = :P_FILE_NAME;
    IF (V_RAW_COUNT <> P_EXPECTED_RECORDS OR
        V_DISTINCT_ROWS <> P_EXPECTED_RECORDS OR V_METADATA_ERRORS <> 0) THEN
        RETURN ''REJECTED: Landing reconciliation failed'';
    END IF;

    -- COPY_HISTORY table name is constructed only from allowlisted entities.
    V_SQL := ''SELECT COUNT(*) AS N FROM TABLE(ZEBRA_DB.INFORMATION_SCHEMA.COPY_HISTORY(''
        || ''TABLE_NAME => '' || CHR(39) || V_LANDING || CHR(39)
        || '', START_TIME => DATEADD(DAY,-14,CURRENT_TIMESTAMP())))''
        || '' WHERE FILE_NAME = ? AND PIPE_NAME = ?''
        || '' AND PIPE_SCHEMA_NAME = ''''RAW'''' AND PIPE_CATALOG_NAME = ''''ZEBRA_DB''''''
        || '' AND UPPER(STATUS) = ''''LOADED'''' AND ROW_COUNT = ? AND ROW_PARSED = ?''
        || '' AND FILE_SIZE = ? AND ERROR_COUNT = 0'';
    V_HISTORY := (EXECUTE IMMEDIATE :V_SQL USING (V_BASE_FILE, V_PIPE_SHORT,
        P_EXPECTED_RECORDS, P_EXPECTED_RECORDS, P_FILE_SIZE_BYTES));
    FOR R IN V_HISTORY DO
        V_HISTORY_COUNT := R.N;
    END FOR;
    IF (V_HISTORY_COUNT IS DISTINCT FROM 1) THEN
        RETURN ''REJECTED: Successful load history missing or ambiguous'';
    END IF;

    -- 10. Build ordered business column lists

    FOR I IN 1 TO V_COLUMN_COUNT DO

        V_COLUMN_NAME :=
            GET(V_BUSINESS_COLUMNS, I - 1)::VARCHAR;

        IF (I > 1) THEN

            V_COLUMN_LIST :=
                V_COLUMN_LIST || '', '';

            V_POSITION_LIST :=
                V_POSITION_LIST || '', '';

        END IF;

        V_COLUMN_LIST :=

            V_COLUMN_LIST || V_COLUMN_NAME;

        V_POSITION_LIST :=

            V_POSITION_LIST || ''T.$'' || TO_VARCHAR(I);

    END FOR;


    -- 11. Generate unique identifiers

    V_BATCH_ID := UUID_STRING();

    V_FILE_INGESTION_ID := UUID_STRING();


    -- 12. Register batch and source file
    V_STEP := ''REGISTER_BATCH'';

    BEGIN TRANSACTION;

    V_TRANSACTION_OPEN := TRUE;


    IF (V_RETRY_ID IS NOT NULL) THEN
        UPDATE ZEBRA_DB.CONTROL.FILE_RETRY_AUTHORIZATION
        SET RETRY_STATUS = ''CONSUMED'',
            RETRY_BATCH_ID = :V_BATCH_ID,
            CONSUMED_AT = CURRENT_TIMESTAMP()
        WHERE RETRY_ID = :V_RETRY_ID
          AND RETRY_STATUS = ''APPROVED'';
        V_CONSUMED_COUNT := SQLROWCOUNT;
        IF (V_CONSUMED_COUNT <> 1) THEN
            ROLLBACK;
            V_TRANSACTION_OPEN := FALSE;
            RETURN ''REJECTED: Retry authorization could not be consumed'';
        END IF;
    END IF;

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
        :V_ENTITY,
        :V_SOURCE_SYSTEM,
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
        :V_ENTITY,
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


    -- 13. Start atomic ingestion transaction

    BEGIN TRANSACTION;

    V_TRANSACTION_OPEN := TRUE;


    -- 14. Promote landed rows into RAW (no second file COPY).
    V_STEP := ''LANDING_PROMOTION'';
    V_SQL := ''INSERT INTO '' || V_RAW_TABLE || '' ('' || V_COLUMN_LIST
        || '', SOURCE_VERSION, BATCH_ID, SOURCE_FILE_NAME, SOURCE_FILE_ROW_NUMBER,''
        || '' SOURCE_FILE_CONTENT_KEY, INGESTED_AT) SELECT '' || V_COLUMN_LIST
        || '', SOURCE_VERSION, ?, SOURCE_FILE_NAME, SOURCE_FILE_ROW_NUMBER,''
        || '' SOURCE_FILE_CONTENT_KEY, CONVERT_TIMEZONE(''''UTC'''', INGESTED_AT)::TIMESTAMP_NTZ''
        || '' FROM '' || V_LANDING || '' WHERE SOURCE_FILE_NAME = ? AND SOURCE_FILE_CONTENT_KEY = ?'';
    EXECUTE IMMEDIATE :V_SQL USING (V_BATCH_ID, P_FILE_NAME, P_CONTENT_KEY);

    -- 15. Generate source record hashes
    V_STEP := ''HASH_GENERATION'';

    V_SQL :=

        ''UPDATE '' || V_RAW_TABLE

        || '' SET SOURCE_RECORD_HASH =

            SHA2(
                TO_JSON(
                    ARRAY_CONSTRUCT(''

        || V_COLUMN_LIST

        || '')
                ),
                256
            )

            WHERE BATCH_ID = ?'';


    EXECUTE IMMEDIATE :V_SQL
        USING (V_BATCH_ID);


    -- 16. Verify RAW ingestion and metadata
    V_STEP := ''RAW_RECONCILIATION'';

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

                OR SOURCE_FILE_ROW_NUMBER IS NULL

                OR SOURCE_FILE_ROW_NUMBER <= 0

            ),

            0

        )

    INTO

        :V_RAW_COUNT,
        :V_DISTINCT_ROWS,
        :V_METADATA_ERRORS

    FROM IDENTIFIER(:V_RAW_TABLE)

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (

        V_RAW_COUNT <> P_EXPECTED_RECORDS

        OR V_RAW_COUNT <> V_DISTINCT_ROWS

        OR V_METADATA_ERRORS > 0

    ) THEN

        RAISE E_RECONCILIATION;

    END IF;


    -- 17. Update batch loading status

    UPDATE ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL

    SET

        INGESTION_STATUS = ''RAW_LOADED'',

        LOADED_FILE_COUNT = 1,

        RAW_RECORD_COUNT = :V_RAW_COUNT

    WHERE BATCH_ID = :V_BATCH_ID;


    UPDATE ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL

    SET INGESTION_STATUS = ''VALIDATING''

    WHERE BATCH_ID = :V_BATCH_ID;


    -- 18. Perform compatibility validation
    V_STEP := ''COMPATIBILITY_VALIDATION'';

    SELECT

        COALESCE(

            COUNT_IF(
                COMPATIBILITY_STATUS = ''COMPATIBLE''
            ),

            0

        ),

        COALESCE(

            COUNT_IF(
                COMPATIBILITY_STATUS IS DISTINCT FROM ''COMPATIBLE''
            ),

            0

        )

    INTO

        :V_COMPATIBLE_COUNT,
        :V_INCOMPATIBLE_COUNT

    FROM IDENTIFIER(:V_COMPATIBILITY_VIEW)

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (V_INCOMPATIBLE_COUNT > 0) THEN

        RAISE E_COMPATIBILITY;

    END IF;


    IF (V_COMPATIBLE_COUNT <> V_RAW_COUNT) THEN

        RAISE E_RECONCILIATION;

    END IF;


    -- 19. Transfer compatible records
    V_STEP := ''PROCESSING_INSERT'';

    V_SQL :=

        ''INSERT INTO ''

        || V_PROCESSING_TABLE || '' (''

        || V_COLUMN_LIST ||

        '', BATCH_ID,
           SOURCE_VERSION,
           SOURCE_FILE_NAME,
           SOURCE_FILE_ROW_NUMBER,
           INGESTED_AT

        )

        SELECT ''

        || V_COLUMN_LIST ||

        '', BATCH_ID,
           PARSED_SOURCE_VERSION,
           SOURCE_FILE_NAME,
           SOURCE_FILE_ROW_NUMBER,
           INGESTED_AT

        FROM ''

        || V_COMPATIBILITY_VIEW ||

        '' WHERE BATCH_ID = ?

          AND COMPATIBILITY_STATUS = ''''COMPATIBLE'''''';


    EXECUTE IMMEDIATE :V_SQL
        USING (V_BATCH_ID);


    -- 20. Reconcile processing source
    V_STEP := ''PROCESSING_RECONCILIATION'';

    SELECT COUNT(*)

    INTO :V_SOURCE_COUNT

    FROM IDENTIFIER(:V_PROCESSING_TABLE)

    WHERE BATCH_ID = :V_BATCH_ID;


    IF (V_SOURCE_COUNT <> V_RAW_COUNT) THEN

        RAISE E_RECONCILIATION;

    END IF;


    -- 21. Complete file ingestion registry
    V_STEP := ''FINALIZE_INGESTION'';

    UPDATE ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY

    SET

        INGESTION_STATUS = ''SUCCESS'',

        ROWS_LOADED = :V_RAW_COUNT,

        COMPLETED_AT = CURRENT_TIMESTAMP(),

        ERROR_MESSAGE = NULL

    WHERE FILE_INGESTION_ID = :V_FILE_INGESTION_ID;


    -- 22. Mark batch READY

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


    -- 23. Commit ingestion

    COMMIT;

    V_TRANSACTION_OPEN := FALSE;


    RETURN

        ''READY: Entity '' || V_ENTITY

        || '' | Batch: '' || V_BATCH_ID

        || '' | File: '' || P_FILE_NAME

        || '' | RAW records: '' || V_RAW_COUNT

        || '' | Processing records: '' || V_SOURCE_COUNT;


EXCEPTION

    WHEN OTHER THEN

        V_ERROR := ''STEP='' || V_STEP || '' | '' || SQLERRM
            || '' | EXPECTED='' || COALESCE(TO_VARCHAR(P_EXPECTED_RECORDS), ''NULL'')
            || '' | RAW='' || V_RAW_COUNT
            || '' | DISTINCT_ROWS='' || V_DISTINCT_ROWS
            || '' | METADATA_ERRORS='' || V_METADATA_ERRORS
            || '' | COMPATIBLE='' || V_COMPATIBLE_COUNT
            || '' | INCOMPATIBLE='' || V_INCOMPATIBLE_COUNT
            || '' | PROCESSING='' || V_SOURCE_COUNT;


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
