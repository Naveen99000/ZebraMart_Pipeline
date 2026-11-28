-- Project: ZebraMart
-- Object: "ZEBRA_DB"."ORCHESTRATION"."PROCESS_PENDING_BATCHES"(NUMBER)
-- Type: PROCEDURE
-- Reference DDL: review before deployment

CREATE OR REPLACE PROCEDURE ZEBRA_DB.ORCHESTRATION.PROCESS_PENDING_BATCHES("P_MAX_BATCHES" NUMBER(38,0))
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

    V_ENTITY VARCHAR;
    V_BATCH_ID VARCHAR;

    V_RESULT VARCHAR;
    V_SYNC_RESULT VARCHAR;

    V_ATTEMPTED NUMBER DEFAULT 0;
    V_SUCCESS NUMBER DEFAULT 0;
    V_BLOCKED NUMBER DEFAULT 0;

    V_QUEUE_COUNT NUMBER DEFAULT 0;
    V_REMAINING_COUNT NUMBER DEFAULT 0;

    V_AUDIT_COUNT NUMBER DEFAULT 0;
    V_BATCH_STATUS VARCHAR;

    V_EXECUTION_DETAILS VARCHAR DEFAULT '''';

    E_UNEXPECTED_STATUS EXCEPTION (
        -20010,
        ''Dispatched batch has unexpected processing status''
    );

BEGIN

    -- 1. Validate execution limit

    IF (
        P_MAX_BATCHES IS NULL
        OR P_MAX_BATCHES < 1
        OR P_MAX_BATCHES > 100
        OR P_MAX_BATCHES <> TRUNC(P_MAX_BATCHES)
    ) THEN

        RETURN ''REJECTED: Invalid maximum batch count'';

    END IF;


    -- 2. Recover any outstanding customer synchronization

    CALL ZEBRA_DB.CURATED.SYNC_CUSTOMERS()
    INTO :V_SYNC_RESULT;


    -- 3. Process batches sequentially

    WHILE (V_ATTEMPTED < P_MAX_BATCHES) DO


        -- Refresh queue after each batch

        SELECT COUNT(*)

        INTO :V_QUEUE_COUNT

        FROM
            ZEBRA_DB.ORCHESTRATION.PIPELINE_DISPATCH_QUEUE_VW;


        IF (V_QUEUE_COUNT = 0) THEN

            BREAK;

        END IF;


        -- Select highest-priority eligible batch

        SELECT
            SOURCE_TABLE,
            BATCH_ID

        INTO
            :V_ENTITY,
            :V_BATCH_ID

        FROM
            ZEBRA_DB.ORCHESTRATION.PIPELINE_DISPATCH_QUEUE_VW

        WHERE DISPATCH_ORDER = 1;


        -- Dispatch selected batch

        CALL ZEBRA_DB.ORCHESTRATION.DISPATCH_ENTITY_BATCH(
            :V_ENTITY,
            :V_BATCH_ID
        )
        INTO :V_RESULT;


        V_ATTEMPTED := V_ATTEMPTED + 1;


        -- Verify authoritative batch audit status

        SELECT
            COUNT(*),
            MAX(BATCH_STATUS)

        INTO
            :V_AUDIT_COUNT,
            :V_BATCH_STATUS

        FROM ZEBRA_DB.CONTROL.PIPELINE_BATCH_AUDIT

        WHERE BATCH_ID = :V_BATCH_ID;


        IF (V_AUDIT_COUNT <> 1) THEN

            RAISE E_UNEXPECTED_STATUS;

        END IF;


        IF (V_BATCH_STATUS = ''SUCCESS'') THEN

            V_SUCCESS := V_SUCCESS + 1;


        ELSEIF (V_BATCH_STATUS = ''BLOCKED'') THEN

            V_BLOCKED := V_BLOCKED + 1;


        ELSE

            RAISE E_UNEXPECTED_STATUS;

        END IF;


        -- Collect execution details

        V_EXECUTION_DETAILS :=

            V_EXECUTION_DETAILS

            || '' | ''

            || COALESCE(V_RESULT, ''UNKNOWN_RESULT'');


    END WHILE;


    -- 4. Check remaining eligible batches

    SELECT COUNT(*)

    INTO :V_REMAINING_COUNT

    FROM
        ZEBRA_DB.ORCHESTRATION.PIPELINE_DISPATCH_QUEUE_VW;


    -- 5. Return empty queue result

    IF (V_ATTEMPTED = 0) THEN

        RETURN

            ''NO_ELIGIBLE_BATCHES''

            || '' | Customer sync: ''

            || COALESCE(V_SYNC_RESULT, ''UNKNOWN_RESULT'');

    END IF;


    -- 6. Return execution summary

    RETURN

        ''ORCHESTRATION_COMPLETED''

        || '' | Attempted: '' || V_ATTEMPTED

        || '' | Success: '' || V_SUCCESS

        || '' | Blocked: '' || V_BLOCKED

        || '' | Remaining eligible: '' || V_REMAINING_COUNT

        || V_EXECUTION_DETAILS;


EXCEPTION

    WHEN OTHER THEN

        RAISE;

END;

';
