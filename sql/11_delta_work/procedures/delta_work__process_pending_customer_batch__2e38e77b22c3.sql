-- Project: ZebraMart
-- Object: "ZEBRA_DB"."DELTA_WORK"."PROCESS_PENDING_CUSTOMER_BATCH"()
-- Type: PROCEDURE
-- Reference DDL: review before deployment

CREATE OR REPLACE PROCEDURE ZEBRA_DB.DELTA_WORK.PROCESS_PENDING_CUSTOMER_BATCH()
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    V_BATCH_ID VARCHAR;
    V_RESULT VARCHAR;
    V_SYNC_RESULT VARCHAR;

BEGIN

    -- 1. Recover any previous synchronization gap

    CALL ZEBRA_DB.CURATED.SYNC_CUSTOMERS()
    INTO :V_SYNC_RESULT;


    -- 2. Identify the oldest READY batch

    SELECT MIN_BY(
        BATCH_ID,
        FIRST_INGESTED_AT
    )

    INTO :V_BATCH_ID

    FROM
    ZEBRA_DB.DELTA_WORK.CUSTOMER_PENDING_BATCHES_VW;


    -- 3. Handle an empty processing queue

    IF (V_BATCH_ID IS NULL) THEN

        RETURN ''NO_PENDING_BATCHES''
            || '' | '' || V_SYNC_RESULT;

    END IF;


    -- 4. Execute customer incremental processing

    CALL ZEBRA_DB.DELTA_WORK.PROCESS_CUSTOMER_BATCH(
        :V_BATCH_ID
    )

    INTO :V_RESULT;


    -- 5. Publish successful processing to CURATED

    IF (STARTSWITH(V_RESULT, ''SUCCESS:'')) THEN

        CALL ZEBRA_DB.CURATED.SYNC_CUSTOMERS()
        INTO :V_SYNC_RESULT;

        RETURN V_RESULT
            || '' | '' || V_SYNC_RESULT;

    END IF;


    -- 6. Return blocked or rejected processing results

    RETURN V_RESULT;

END;
';
