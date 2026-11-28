BEGIN;

SET LOCAL ROLE zebramart_owner;


-- 1. EXTRACTION BATCH TRACKING

CREATE TABLE control.extraction_batches (

    extraction_batch_id UUID PRIMARY KEY
        DEFAULT gen_random_uuid(),

    entity_name VARCHAR(50) NOT NULL
        CHECK (
            entity_name IN (
                'CUSTOMERS',
                'RESTAURANTS',
                'FOOD_CATEGORIES',
                'MENU_ITEMS',
                'MENU_ITEM_PRICES'
            )
        ),

    batch_status VARCHAR(20) NOT NULL
        DEFAULT 'CREATED'
        CHECK (
            batch_status IN (
                'CREATED',
                'EXTRACTED',
                'SUBMITTED',
                'SUCCESS',
                'FAILED'
            )
        ),

    event_count INTEGER NOT NULL
        CHECK (event_count > 0),

    file_name VARCHAR(500) UNIQUE,

    file_checksum VARCHAR(64),

    snowflake_batch_id VARCHAR(36) UNIQUE,

    pass_record_count INTEGER
        CHECK (pass_record_count >= 0),

    quarantine_record_count INTEGER
        CHECK (quarantine_record_count >= 0),

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    extracted_at TIMESTAMPTZ,

    submitted_at TIMESTAMPTZ,

    completed_at TIMESTAMPTZ,

    error_message TEXT,

    CONSTRAINT chk_successful_batch
        CHECK (
            batch_status <> 'SUCCESS'
            OR (
                snowflake_batch_id IS NOT NULL
                AND completed_at IS NOT NULL
                AND file_name IS NOT NULL
                AND file_checksum IS NOT NULL
                AND pass_record_count IS NOT NULL
                AND quarantine_record_count IS NOT NULL
                AND pass_record_count
                    + quarantine_record_count = event_count
            )
        )

);


-- 2. BATCH EVENT MEMBERSHIP

CREATE TABLE control.extraction_batch_events (

    extraction_batch_id UUID NOT NULL,

    event_id BIGINT NOT NULL,

    assigned_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    PRIMARY KEY (
        extraction_batch_id,
        event_id
    ),

    CONSTRAINT fk_batch_event_batch
        FOREIGN KEY (extraction_batch_id)
        REFERENCES control.extraction_batches (
            extraction_batch_id
        )
        ON DELETE RESTRICT,

    CONSTRAINT fk_batch_event_cdc
        FOREIGN KEY (event_id)
        REFERENCES cdc.change_events (
            event_id
        )
        ON DELETE RESTRICT

);


-- 3. SUCCESSFUL EVENT ACKNOWLEDGEMENTS

CREATE TABLE control.event_acknowledgements (

    event_id BIGINT PRIMARY KEY,

    extraction_batch_id UUID NOT NULL,

    acknowledged_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    CONSTRAINT fk_acknowledged_batch_event
        FOREIGN KEY (
            extraction_batch_id,
            event_id
        )
        REFERENCES control.extraction_batch_events (
            extraction_batch_id,
            event_id
        )
        ON DELETE RESTRICT

);


-- 4. SUPPORTING INDEXES

CREATE INDEX idx_extraction_batch_status
ON control.extraction_batches (
    batch_status,
    entity_name
);


CREATE INDEX idx_extraction_batch_events_event
ON control.extraction_batch_events (
    event_id
);


CREATE INDEX idx_acknowledgements_batch
ON control.event_acknowledgements (
    extraction_batch_id,
    event_id
);


COMMIT;