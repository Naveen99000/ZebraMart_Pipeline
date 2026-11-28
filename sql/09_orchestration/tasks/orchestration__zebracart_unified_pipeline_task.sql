-- Project: ZebraMart
-- Object: "ZEBRA_DB"."ORCHESTRATION"."ZEBRACART_UNIFIED_PIPELINE_TASK"
-- Type: TASK
-- Reference DDL: review before deployment

create or replace task ZEBRA_DB.ORCHESTRATION.ZEBRACART_UNIFIED_PIPELINE_TASK
	warehouse=ZEBRA_WH
	schedule='5 MINUTE'
	SUSPEND_TASK_AFTER_NUM_FAILURES=3
	USER_TASK_TIMEOUT_MS=300000
	COMMENT='Centralized dependency-aware processing for all five ZebraCart entities'
	as CALL ZEBRA_DB.ORCHESTRATION.PROCESS_PENDING_BATCHES(5);
