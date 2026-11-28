BEGIN;

SET LOCAL ROLE zebramart_owner;

CREATE UNIQUE INDEX uq_extraction_batch_event
ON control.extraction_batch_events (event_id);


CREATE UNIQUE INDEX uq_single_unfinished_batch
ON control.extraction_batches ((1))
WHERE batch_status <> 'SUCCESS';


COMMIT;