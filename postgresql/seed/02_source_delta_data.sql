BEGIN;

SET LOCAL ROLE zebramart_app;


-- ============================================
-- 1. CUSTOMER CITY CHANGES
-- ============================================

UPDATE source.customers
SET city = 'Visakhapatnam'
WHERE customer_id IN (
    'PG_CUST_000001',
    'PG_CUST_000002',
    'PG_CUST_000003',
    'PG_CUST_000004',
    'PG_CUST_000005'
);


-- ============================================
-- 2. RESTAURANT NAME CHANGES
-- ============================================

UPDATE source.restaurants
SET restaurant_name = restaurant_name || ' Express'
WHERE restaurant_id IN (
    'PG_REST_000001',
    'PG_REST_000002',
    'PG_REST_000003',
    'PG_REST_000004',
    'PG_REST_000005'
);


-- ============================================
-- 3. CATEGORY DESCRIPTION CHANGES
-- ============================================

UPDATE source.food_categories
SET category_description = 'Updated food category description'
WHERE category_id IN (
    'PG_CAT_000001',
    'PG_CAT_000002',
    'PG_CAT_000003',
    'PG_CAT_000004',
    'PG_CAT_000005'
);


-- ============================================
-- 4. MENU ITEM NAME CHANGES
-- ============================================

UPDATE source.menu_items
SET item_name = item_name || ' Special'
WHERE menu_item_id IN (
    'PG_ITEM_000001',
    'PG_ITEM_000002',
    'PG_ITEM_000003',
    'PG_ITEM_000004',
    'PG_ITEM_000005'
);


-- ============================================
-- 5. PRICE CORRECTIONS
-- ============================================

UPDATE source.menu_item_prices
SET price_amount = price_amount + 20
WHERE price_id IN (
    'PG_PRICE_000001',
    'PG_PRICE_000002',
    'PG_PRICE_000003',
    'PG_PRICE_000004',
    'PG_PRICE_000005'
);


COMMIT;