BEGIN;

SET LOCAL ROLE zebramart_owner;


-- 1. UNACKNOWLEDGED CDC EVENTS

CREATE VIEW control.pending_events_vw AS

SELECT
    e.event_id,
    e.entity_name,
    e.business_key,
    e.operation,
    e.source_version,
    e.old_payload,
    e.new_payload,
    e.transaction_id,
    e.captured_at

FROM cdc.change_events e

WHERE NOT EXISTS (

    SELECT 1
    FROM control.event_acknowledgements a
    WHERE a.event_id = e.event_id

);


-- 2. ENTITY EXTRACTION STATUS

CREATE VIEW control.entity_extraction_status_vw AS

WITH entities AS (

    SELECT *
    FROM (
        VALUES
            ('CUSTOMERS', 10),
            ('RESTAURANTS', 20),
            ('FOOD_CATEGORIES', 30),
            ('MENU_ITEMS', 40),
            ('MENU_ITEM_PRICES', 50)
    ) AS t(entity_name, execution_priority)

)

SELECT
    en.entity_name,
    en.execution_priority,

    COUNT(e.event_id) AS total_events,

    COUNT(a.event_id) AS acknowledged_events,

    COUNT(e.event_id)
        - COUNT(a.event_id) AS pending_events

FROM entities en

LEFT JOIN cdc.change_events e
    ON en.entity_name = e.entity_name

LEFT JOIN control.event_acknowledgements a
    ON e.event_id = a.event_id

GROUP BY
    en.entity_name,
    en.execution_priority;


-- 3. EXTRACTION BATCH MONITORING

CREATE VIEW control.extraction_batch_status_vw AS

SELECT
    b.extraction_batch_id,
    b.entity_name,
    b.batch_status,
    b.event_count AS expected_events,

    COUNT(be.event_id) AS assigned_events,

    COUNT(a.event_id) AS acknowledged_events,

    b.file_name,
    b.snowflake_batch_id,
    b.pass_record_count,
    b.quarantine_record_count,
    b.created_at,
    b.completed_at,
    b.error_message

FROM control.extraction_batches b

LEFT JOIN control.extraction_batch_events be
    ON b.extraction_batch_id =
       be.extraction_batch_id

LEFT JOIN control.event_acknowledgements a
    ON be.event_id = a.event_id
    AND be.extraction_batch_id =
        a.extraction_batch_id

GROUP BY b.extraction_batch_id;


COMMIT;