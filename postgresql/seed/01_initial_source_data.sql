BEGIN;

SET LOCAL ROLE zebramart_app;


-- ============================================
-- 1. CUSTOMERS
-- ============================================

INSERT INTO source.customers (
    customer_id,
    first_name,
    last_name,
    email,
    mobile,
    city
)
SELECT
    'PG_CUST_' || LPAD(n::TEXT, 6, '0'),

    (ARRAY[
        'Arjun', 'Rahul', 'Kiran',
        'Priya', 'Sneha'
    ])[1 + (n - 1) % 5],

    (ARRAY[
        'Rao', 'Reddy', 'Sharma',
        'Kumar', 'Patel'
    ])[1 + (n - 1) % 5],

    'customer' || n || '@example.com',

    (9000000000::BIGINT + n)::TEXT,

    (ARRAY[
        'Hyderabad', 'Bangalore',
        'Chennai', 'Mumbai', 'Pune'
    ])[1 + (n - 1) % 5]

FROM generate_series(1, 100) AS g(n);


-- ============================================
-- 2. RESTAURANTS
-- ============================================

INSERT INTO source.restaurants (
    restaurant_id,
    restaurant_name,
    owner_name,
    email,
    city,
    restaurant_status
)
SELECT
    'PG_REST_' || LPAD(n::TEXT, 6, '0'),

    'Zebra Restaurant ' || n,

    'Owner ' || n,

    'restaurant' || n || '@example.com',

    (ARRAY[
        'Hyderabad', 'Bangalore',
        'Chennai', 'Mumbai', 'Pune'
    ])[1 + (n - 1) % 5],

    CASE
        WHEN n % 10 = 0 THEN 'INACTIVE'
        ELSE 'ACTIVE'
    END

FROM generate_series(1, 100) AS g(n);


-- ============================================
-- 3. FOOD CATEGORIES
-- ============================================

INSERT INTO source.food_categories (
    category_id,
    category_name,
    category_description,
    category_status
)
SELECT
    'PG_CAT_' || LPAD(n::TEXT, 6, '0'),

    (ARRAY[
        'Biryani', 'Breakfast', 'Desserts',
        'Beverages', 'Snacks',
        'South Indian', 'North Indian',
        'Chinese', 'Pizza', 'Healthy Food'
    ])[1 + (n - 1) % 10] || ' ' || n,

    'Synthetic food category ' || n,

    CASE
        WHEN n % 10 = 0 THEN 'INACTIVE'
        ELSE 'ACTIVE'
    END

FROM generate_series(1, 100) AS g(n);


-- ============================================
-- 4. MENU ITEMS
-- ============================================

INSERT INTO source.menu_items (
    menu_item_id,
    restaurant_id,
    category_id,
    item_name,
    food_type,
    item_status
)
SELECT
    'PG_ITEM_' || LPAD(n::TEXT, 6, '0'),

    'PG_REST_' || LPAD(n::TEXT, 6, '0'),

    'PG_CAT_' || LPAD(n::TEXT, 6, '0'),

    'Menu Item ' || n,

    (ARRAY[
        'VEG', 'NON_VEG',
        'VEGAN', 'EGGETARIAN'
    ])[1 + (n - 1) % 4],

    CASE
        WHEN n % 10 = 0 THEN 'INACTIVE'
        ELSE 'ACTIVE'
    END

FROM generate_series(1, 100) AS g(n);


-- ============================================
-- 5. MENU ITEM PRICES
-- ============================================

INSERT INTO source.menu_item_prices (
    price_id,
    menu_item_id,
    price_amount,
    currency_code,
    effective_from,
    is_current
)
SELECT
    'PG_PRICE_' || LPAD(n::TEXT, 6, '0'),

    'PG_ITEM_' || LPAD(n::TEXT, 6, '0'),

    (50 + n * 5)::NUMERIC(10, 2),

    'INR',

    CURRENT_DATE,

    TRUE

FROM generate_series(1, 100) AS g(n);


COMMIT;