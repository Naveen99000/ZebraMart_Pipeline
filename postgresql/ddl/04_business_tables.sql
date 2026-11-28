BEGIN;

SET LOCAL ROLE zebramart_owner;

-- 1. CUSTOMERS

CREATE TABLE source.customers (
    customer_id VARCHAR(20) PRIMARY KEY,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(150) NOT NULL,
    mobile VARCHAR(20) NOT NULL,
    city VARCHAR(100) NOT NULL,

    source_version BIGINT NOT NULL DEFAULT 1
        CHECK (source_version > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);


-- 2. RESTAURANTS

CREATE TABLE source.restaurants (
    restaurant_id VARCHAR(20) PRIMARY KEY,
    restaurant_name VARCHAR(150) NOT NULL,
    owner_name VARCHAR(150) NOT NULL,
    email VARCHAR(150) NOT NULL,
    city VARCHAR(100) NOT NULL,

    restaurant_status VARCHAR(30) NOT NULL
        CHECK (restaurant_status IN ('ACTIVE', 'INACTIVE')),

    source_version BIGINT NOT NULL DEFAULT 1
        CHECK (source_version > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);


-- 3. FOOD CATEGORIES

CREATE TABLE source.food_categories (
    category_id VARCHAR(20) PRIMARY KEY,
    category_name VARCHAR(150) NOT NULL,
    category_description VARCHAR(500),

    category_status VARCHAR(30) NOT NULL
        CHECK (category_status IN ('ACTIVE', 'INACTIVE')),

    source_version BIGINT NOT NULL DEFAULT 1
        CHECK (source_version > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);


-- 4. MENU ITEMS

CREATE TABLE source.menu_items (
    menu_item_id VARCHAR(20) PRIMARY KEY,
    restaurant_id VARCHAR(20) NOT NULL,
    category_id VARCHAR(20) NOT NULL,
    item_name VARCHAR(150) NOT NULL,

    food_type VARCHAR(50) NOT NULL
        CHECK (
            food_type IN (
                'VEG',
                'NON_VEG',
                'VEGAN',
                'EGGETARIAN'
            )
        ),

    item_status VARCHAR(30) NOT NULL
        CHECK (item_status IN ('ACTIVE', 'INACTIVE')),

    source_version BIGINT NOT NULL DEFAULT 1
        CHECK (source_version > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_menu_item_restaurant
        FOREIGN KEY (restaurant_id)
        REFERENCES source.restaurants (restaurant_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_menu_item_category
        FOREIGN KEY (category_id)
        REFERENCES source.food_categories (category_id)
        ON DELETE RESTRICT
);


-- 5. MENU ITEM PRICES

CREATE TABLE source.menu_item_prices (
    price_id VARCHAR(20) PRIMARY KEY,
    menu_item_id VARCHAR(20) NOT NULL,

    price_amount NUMERIC(10,2) NOT NULL
        CHECK (price_amount > 0),

    currency_code VARCHAR(3) NOT NULL
        CHECK (currency_code = 'INR'),

    effective_from DATE NOT NULL,
    is_current BOOLEAN NOT NULL DEFAULT TRUE,

    source_version BIGINT NOT NULL DEFAULT 1
        CHECK (source_version > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_price_menu_item
        FOREIGN KEY (menu_item_id)
        REFERENCES source.menu_items (menu_item_id)
        ON DELETE RESTRICT,

    CONSTRAINT uq_price_effective_date
        UNIQUE (
            menu_item_id,
            currency_code,
            effective_from
        )
);


-- 6. FOREIGN KEY INDEXES

CREATE INDEX idx_menu_items_restaurant
ON source.menu_items (restaurant_id);

CREATE INDEX idx_menu_items_category
ON source.menu_items (category_id);


-- 7. ENFORCE ONE CURRENT PRICE PER ITEM AND CURRENCY

CREATE UNIQUE INDEX uq_menu_item_current_price
ON source.menu_item_prices (
    menu_item_id,
    currency_code
)
WHERE is_current = TRUE;

COMMIT;