-- Project: ZebraMart
-- Object: "ZEBRA_DB"."ORCHESTRATION"."DISPATCH_ENTITY_BATCH"(VARCHAR, VARCHAR)
-- Type: PROCEDURE
-- Reference DDL: review before deployment

CREATE OR REPLACE PROCEDURE ZEBRA_DB.ORCHESTRATION.DISPATCH_ENTITY_BATCH("P_SOURCE_TABLE" VARCHAR, "P_BATCH_ID" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

    V_ENTITY VARCHAR;
    V_ELIGIBLE_COUNT NUMBER DEFAULT 0;

    V_CONFIGURED_PROCEDURE VARCHAR;
    V_EXPECTED_PROCEDURE VARCHAR;

    V_RESULT VARCHAR;
    V_SYNC_RESULT VARCHAR;

BEGIN

    -- 1. Normalize entity name

    V_ENTITY := UPPER(TRIM(P_SOURCE_TABLE));


    -- 2. Validate input parameters

    IF (
        V_ENTITY IS NULL

        OR V_ENTITY NOT IN (
            ''CUSTOMERS'',
            ''RESTAURANTS'',
            ''FOOD_CATEGORIES'',
            ''MENU_ITEMS'',
            ''MENU_ITEM_PRICES''
        )

        OR NULLIF(TRIM(P_BATCH_ID), '''') IS NULL

    ) THEN

        RETURN ''REJECTED: Invalid dispatch parameters'';

    END IF;


    -- 3. Verify batch eligibility

    SELECT COUNT(*)

    INTO :V_ELIGIBLE_COUNT

    FROM
        ZEBRA_DB.ORCHESTRATION.PIPELINE_DISPATCH_QUEUE_VW

    WHERE SOURCE_TABLE = :V_ENTITY
      AND BATCH_ID = :P_BATCH_ID;


    IF (V_ELIGIBLE_COUNT <> 1) THEN

        RETURN ''REJECTED: Batch is not uniquely eligible'';

    END IF;


    -- 4. Retrieve configured procedure

    SELECT PROCESSING_PROCEDURE

    INTO :V_CONFIGURED_PROCEDURE

    FROM
        ZEBRA_DB.ORCHESTRATION.PIPELINE_DISPATCH_QUEUE_VW

    WHERE SOURCE_TABLE = :V_ENTITY
      AND BATCH_ID = :P_BATCH_ID;


    -- 5. Determine trusted processing procedure

    V_EXPECTED_PROCEDURE := CASE V_ENTITY

        WHEN ''CUSTOMERS'' THEN
            ''ZEBRA_DB.DELTA_WORK.PROCESS_CUSTOMER_BATCH''

        WHEN ''RESTAURANTS'' THEN
            ''ZEBRA_DB.DELTA_WORK.PROCESS_RESTAURANT_BATCH''

        WHEN ''FOOD_CATEGORIES'' THEN
            ''ZEBRA_DB.DELTA_WORK.PROCESS_FOOD_CATEGORY_BATCH''

        WHEN ''MENU_ITEMS'' THEN
            ''ZEBRA_DB.DELTA_WORK.PROCESS_MENU_ITEM_BATCH''

        WHEN ''MENU_ITEM_PRICES'' THEN
            ''ZEBRA_DB.DELTA_WORK.PROCESS_MENU_ITEM_PRICE_BATCH''

    END;


    -- 6. Verify trusted configuration

    IF (
        V_CONFIGURED_PROCEDURE
        IS DISTINCT FROM V_EXPECTED_PROCEDURE
    ) THEN

        RETURN ''REJECTED: Untrusted processing configuration'';

    END IF;


    -- 7. Dispatch to entity-specific procedure

    IF (V_ENTITY = ''CUSTOMERS'') THEN

        CALL ZEBRA_DB.CURATED.SYNC_CUSTOMERS()
        INTO :V_SYNC_RESULT;

        CALL ZEBRA_DB.DELTA_WORK.PROCESS_CUSTOMER_BATCH(
            :P_BATCH_ID
        )
        INTO :V_RESULT;

        IF (STARTSWITH(V_RESULT, ''SUCCESS'')) THEN

            CALL ZEBRA_DB.CURATED.SYNC_CUSTOMERS()
            INTO :V_SYNC_RESULT;

            V_RESULT := V_RESULT
                || '' | Customer sync: ''
                || V_SYNC_RESULT;

        END IF;


    ELSEIF (V_ENTITY = ''RESTAURANTS'') THEN

        CALL ZEBRA_DB.DELTA_WORK.PROCESS_RESTAURANT_BATCH(
            :P_BATCH_ID
        )
        INTO :V_RESULT;


    ELSEIF (V_ENTITY = ''FOOD_CATEGORIES'') THEN

        CALL ZEBRA_DB.DELTA_WORK.PROCESS_FOOD_CATEGORY_BATCH(
            :P_BATCH_ID
        )
        INTO :V_RESULT;


    ELSEIF (V_ENTITY = ''MENU_ITEMS'') THEN

        CALL ZEBRA_DB.DELTA_WORK.PROCESS_MENU_ITEM_BATCH(
            :P_BATCH_ID
        )
        INTO :V_RESULT;


    ELSEIF (V_ENTITY = ''MENU_ITEM_PRICES'') THEN

        CALL ZEBRA_DB.DELTA_WORK.PROCESS_MENU_ITEM_PRICE_BATCH(
            :P_BATCH_ID
        )
        INTO :V_RESULT;

    END IF;


    -- 8. Return execution result

    RETURN

        ''ENTITY: '' || V_ENTITY

        || '' | BATCH: '' || P_BATCH_ID

        || '' | RESULT: ''
        || COALESCE(V_RESULT, ''UNKNOWN_RESULT'');


EXCEPTION

    WHEN OTHER THEN

        RAISE;

END;

';
