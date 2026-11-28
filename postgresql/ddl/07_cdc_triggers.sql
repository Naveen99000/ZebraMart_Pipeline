BEGIN;

SET LOCAL ROLE zebramart_owner;

CREATE OR REPLACE FUNCTION cdc.capture_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE

    v_entity_name TEXT := TG_ARGV[0];

    v_business_key_column TEXT := TG_ARGV[1];

    v_business_key TEXT;

    v_old_payload JSONB;

    v_new_payload JSONB;

BEGIN

    -- Ignore unchanged updates
    IF TG_OP = 'UPDATE' THEN

        IF NEW.source_version = OLD.source_version THEN
            RETURN NEW;
        END IF;

    END IF;


    -- Extract business key
    v_business_key :=
        to_jsonb(NEW) ->> v_business_key_column;


    -- Capture new business values
    v_new_payload :=
        to_jsonb(NEW)
        - ARRAY[
            'source_version',
            'created_at',
            'updated_at'
        ];


    -- Capture previous business values
    IF TG_OP = 'UPDATE' THEN

        v_old_payload :=
            to_jsonb(OLD)
            - ARRAY[
                'source_version',
                'created_at',
                'updated_at'
            ];

    ELSE

        v_old_payload := NULL;

    END IF;


    -- Store the change event
    INSERT INTO cdc.change_events (
        entity_name,
        business_key,
        operation,
        source_version,
        old_payload,
        new_payload,
        transaction_id
    )
    VALUES (
        v_entity_name,
        v_business_key,
        TG_OP,
        NEW.source_version,
        v_old_payload,
        v_new_payload,
        txid_current()
    );


    RETURN NEW;

END;
$$;


-- Restrict direct function execution

REVOKE ALL
ON FUNCTION cdc.capture_change()
FROM PUBLIC;


-- 1. CUSTOMERS

CREATE TRIGGER trg_customers_cdc
AFTER INSERT OR UPDATE
ON source.customers
FOR EACH ROW
EXECUTE FUNCTION cdc.capture_change(
    'CUSTOMERS',
    'customer_id'
);


-- 2. RESTAURANTS

CREATE TRIGGER trg_restaurants_cdc
AFTER INSERT OR UPDATE
ON source.restaurants
FOR EACH ROW
EXECUTE FUNCTION cdc.capture_change(
    'RESTAURANTS',
    'restaurant_id'
);


-- 3. FOOD CATEGORIES

CREATE TRIGGER trg_food_categories_cdc
AFTER INSERT OR UPDATE
ON source.food_categories
FOR EACH ROW
EXECUTE FUNCTION cdc.capture_change(
    'FOOD_CATEGORIES',
    'category_id'
);


-- 4. MENU ITEMS

CREATE TRIGGER trg_menu_items_cdc
AFTER INSERT OR UPDATE
ON source.menu_items
FOR EACH ROW
EXECUTE FUNCTION cdc.capture_change(
    'MENU_ITEMS',
    'menu_item_id'
);


-- 5. MENU ITEM PRICES

CREATE TRIGGER trg_menu_item_prices_cdc
AFTER INSERT OR UPDATE
ON source.menu_item_prices
FOR EACH ROW
EXECUTE FUNCTION cdc.capture_change(
    'MENU_ITEM_PRICES',
    'price_id'
);

COMMIT;