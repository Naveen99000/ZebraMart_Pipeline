BEGIN;

SET LOCAL ROLE zebramart_owner;

-- Reusable source version management function

CREATE OR REPLACE FUNCTION source.manage_source_version()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
DECLARE
    v_business_key TEXT := TG_ARGV[0];
BEGIN

    -- New records always start at version 1
    IF TG_OP = 'INSERT' THEN

        NEW.source_version := 1;
        NEW.created_at := clock_timestamp();
        NEW.updated_at := NEW.created_at;

        RETURN NEW;

    END IF;


    -- Prevent business primary key modifications
    IF (to_jsonb(NEW) -> v_business_key)
        IS DISTINCT FROM
       (to_jsonb(OLD) -> v_business_key)
    THEN
        RAISE EXCEPTION
            'Business primary key cannot be modified: %',
            v_business_key;
    END IF;


    -- Prevent manual source version modifications
    IF NEW.source_version IS DISTINCT FROM OLD.source_version
    THEN
        RAISE EXCEPTION
            'SOURCE_VERSION is managed automatically';
    END IF;


    -- Preserve original creation timestamp
    NEW.created_at := OLD.created_at;


    -- Compare business attributes only
    IF (
        to_jsonb(NEW)
        - ARRAY[
            'source_version',
            'created_at',
            'updated_at'
        ]
    )
    IS DISTINCT FROM
    (
        to_jsonb(OLD)
        - ARRAY[
            'source_version',
            'created_at',
            'updated_at'
        ]
    )
    THEN

        NEW.source_version := OLD.source_version + 1;
        NEW.updated_at := clock_timestamp();

    ELSE

        -- No business attribute change
        NEW.source_version := OLD.source_version;
        NEW.updated_at := OLD.updated_at;

    END IF;

    RETURN NEW;

END;
$$;


-- 1. CUSTOMERS

CREATE TRIGGER trg_customers_source_version
BEFORE INSERT OR UPDATE
ON source.customers
FOR EACH ROW
EXECUTE FUNCTION source.manage_source_version(
    'customer_id'
);


-- 2. RESTAURANTS

CREATE TRIGGER trg_restaurants_source_version
BEFORE INSERT OR UPDATE
ON source.restaurants
FOR EACH ROW
EXECUTE FUNCTION source.manage_source_version(
    'restaurant_id'
);


-- 3. FOOD CATEGORIES

CREATE TRIGGER trg_food_categories_source_version
BEFORE INSERT OR UPDATE
ON source.food_categories
FOR EACH ROW
EXECUTE FUNCTION source.manage_source_version(
    'category_id'
);


-- 4. MENU ITEMS

CREATE TRIGGER trg_menu_items_source_version
BEFORE INSERT OR UPDATE
ON source.menu_items
FOR EACH ROW
EXECUTE FUNCTION source.manage_source_version(
    'menu_item_id'
);


-- 5. MENU ITEM PRICES

CREATE TRIGGER trg_menu_item_prices_source_version
BEFORE INSERT OR UPDATE
ON source.menu_item_prices
FOR EACH ROW
EXECUTE FUNCTION source.manage_source_version(
    'price_id'
);

COMMIT;