BEGIN;

SET LOCAL ROLE zebramart_owner;

CREATE TABLE cdc.change_events (

    event_id BIGINT
        GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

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

    business_key VARCHAR(20) NOT NULL,

    operation VARCHAR(10) NOT NULL
        CHECK (operation IN ('INSERT', 'UPDATE')),

    source_version BIGINT NOT NULL
        CHECK (source_version > 0),

    old_payload JSONB,

    new_payload JSONB NOT NULL,

    transaction_id BIGINT NOT NULL,

    captured_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    CONSTRAINT uq_cdc_entity_version
        UNIQUE (
            entity_name,
            business_key,
            source_version
        ),

    CONSTRAINT chk_cdc_operation_payload
        CHECK (
            (operation = 'INSERT' AND old_payload IS NULL)
            OR
            (operation = 'UPDATE' AND old_payload IS NOT NULL)
        ),

    CONSTRAINT chk_cdc_new_payload
        CHECK (
            jsonb_typeof(new_payload) = 'object'
        )

);


CREATE INDEX idx_cdc_entity_event
ON cdc.change_events (
    entity_name,
    event_id
);


CREATE INDEX idx_cdc_captured_at
ON cdc.change_events (
    captured_at
);

COMMIT;