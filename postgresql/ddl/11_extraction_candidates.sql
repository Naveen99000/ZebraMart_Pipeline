BEGIN;

SET LOCAL ROLE zebramart_owner;


CREATE OR REPLACE VIEW
control.extraction_candidates_vw AS

WITH ranked_events AS (

    SELECT
        p.event_id,
        p.entity_name,
        p.business_key,
        p.operation,
        p.source_version,
        p.old_payload,
        p.new_payload,
        p.transaction_id,
        p.captured_at,

        ROW_NUMBER() OVER (
            PARTITION BY
                p.entity_name,
                p.business_key
            ORDER BY
                p.source_version,
                p.event_id
        ) AS version_rank

    FROM control.pending_events_vw p

)

SELECT
    r.event_id,
    r.entity_name,
    r.business_key,
    r.operation,
    r.source_version,
    r.old_payload,
    r.new_payload,
    r.transaction_id,
    r.captured_at

FROM ranked_events r

WHERE r.version_rank = 1

AND NOT EXISTS (

    SELECT 1

    FROM control.extraction_batch_events be

    WHERE be.event_id = r.event_id

);


GRANT SELECT
ON control.extraction_candidates_vw
TO zebramart_etl;


COMMIT;