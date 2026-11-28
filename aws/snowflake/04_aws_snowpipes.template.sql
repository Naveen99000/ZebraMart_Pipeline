-- Project: ZebraMart
-- Channel: AWS_S3
-- Deployment template only
-- Prerequisites:
-- 1. Configured storage integration
-- 2. External stage
-- 3. AWS landing tables

USE ROLE ACCOUNTADMIN;
USE DATABASE ZEBRA_DB;
USE SCHEMA RAW;


-- =====================================================
-- 1. CUSTOMERS
-- =====================================================

CREATE PIPE IF NOT EXISTS CUSTOMERS_S3_SNOWPIPE
AUTO_INGEST = TRUE
AS
COPY INTO CUSTOMERS_S3_LANDING (
    CUSTOMER_ID,
    FIRST_NAME,
    LAST_NAME,
    EMAIL,
    MOBILE,
    CITY,
    SOURCE_VERSION,
    SOURCE_FILE_NAME,
    SOURCE_FILE_ROW_NUMBER,
    SOURCE_FILE_CONTENT_KEY,
    INGESTED_AT
)
FROM (
    SELECT
        T.$1,
        T.$2,
        T.$3,
        T.$4,
        T.$5,
        T.$6,
        T.$7,
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER,
        METADATA$FILE_CONTENT_KEY,
        METADATA$START_SCAN_TIME
    FROM
        @ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE/customers_delta/ T
)
FILE_FORMAT = (
    FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
)
PATTERN = '.*customers_delta_[A-Za-z0-9_-]+[.]csv'
ON_ERROR = 'SKIP_FILE';


-- =====================================================
-- 2. RESTAURANTS
-- =====================================================

CREATE PIPE IF NOT EXISTS RESTAURANTS_S3_SNOWPIPE
AUTO_INGEST = TRUE
AS
COPY INTO RESTAURANTS_S3_LANDING (
    RESTAURANT_ID,
    RESTAURANT_NAME,
    OWNER_NAME,
    EMAIL,
    CITY,
    RESTAURANT_STATUS,
    SOURCE_VERSION,
    SOURCE_FILE_NAME,
    SOURCE_FILE_ROW_NUMBER,
    SOURCE_FILE_CONTENT_KEY,
    INGESTED_AT
)
FROM (
    SELECT
        T.$1,
        T.$2,
        T.$3,
        T.$4,
        T.$5,
        T.$6,
        T.$7,
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER,
        METADATA$FILE_CONTENT_KEY,
        METADATA$START_SCAN_TIME
    FROM
        @ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE/restaurants_delta/ T
)
FILE_FORMAT = (
    FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
)
PATTERN = '.*restaurants_delta_[A-Za-z0-9_-]+[.]csv'
ON_ERROR = 'SKIP_FILE';


-- =====================================================
-- 3. FOOD CATEGORIES
-- =====================================================

CREATE PIPE IF NOT EXISTS FOOD_CATEGORIES_S3_SNOWPIPE
AUTO_INGEST = TRUE
AS
COPY INTO FOOD_CATEGORIES_S3_LANDING (
    CATEGORY_ID,
    CATEGORY_NAME,
    CATEGORY_DESCRIPTION,
    CATEGORY_STATUS,
    SOURCE_VERSION,
    SOURCE_FILE_NAME,
    SOURCE_FILE_ROW_NUMBER,
    SOURCE_FILE_CONTENT_KEY,
    INGESTED_AT
)
FROM (
    SELECT
        T.$1,
        T.$2,
        T.$3,
        T.$4,
        T.$5,
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER,
        METADATA$FILE_CONTENT_KEY,
        METADATA$START_SCAN_TIME
    FROM
        @ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE/food_categories_delta/ T
)
FILE_FORMAT = (
    FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
)
PATTERN = '.*food_categories_delta_[A-Za-z0-9_-]+[.]csv'
ON_ERROR = 'SKIP_FILE';


-- =====================================================
-- 4. MENU ITEMS
-- =====================================================

CREATE PIPE IF NOT EXISTS MENU_ITEMS_S3_SNOWPIPE
AUTO_INGEST = TRUE
AS
COPY INTO MENU_ITEMS_S3_LANDING (
    MENU_ITEM_ID,
    RESTAURANT_ID,
    CATEGORY_ID,
    ITEM_NAME,
    FOOD_TYPE,
    ITEM_STATUS,
    SOURCE_VERSION,
    SOURCE_FILE_NAME,
    SOURCE_FILE_ROW_NUMBER,
    SOURCE_FILE_CONTENT_KEY,
    INGESTED_AT
)
FROM (
    SELECT
        T.$1,
        T.$2,
        T.$3,
        T.$4,
        T.$5,
        T.$6,
        T.$7,
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER,
        METADATA$FILE_CONTENT_KEY,
        METADATA$START_SCAN_TIME
    FROM
        @ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE/menu_items_delta/ T
)
FILE_FORMAT = (
    FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
)
PATTERN = '.*menu_items_delta_[A-Za-z0-9_-]+[.]csv'
ON_ERROR = 'SKIP_FILE';


-- =====================================================
-- 5. MENU ITEM PRICES
-- =====================================================

CREATE PIPE IF NOT EXISTS MENU_ITEM_PRICES_S3_SNOWPIPE
AUTO_INGEST = TRUE
AS
COPY INTO MENU_ITEM_PRICES_S3_LANDING (
    PRICE_ID,
    MENU_ITEM_ID,
    PRICE_AMOUNT,
    CURRENCY_CODE,
    EFFECTIVE_FROM,
    IS_CURRENT,
    SOURCE_VERSION,
    SOURCE_FILE_NAME,
    SOURCE_FILE_ROW_NUMBER,
    SOURCE_FILE_CONTENT_KEY,
    INGESTED_AT
)
FROM (
    SELECT
        T.$1,
        T.$2,
        T.$3,
        T.$4,
        T.$5,
        T.$6,
        T.$7,
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER,
        METADATA$FILE_CONTENT_KEY,
        METADATA$START_SCAN_TIME
    FROM
        @ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE/menu_item_prices_delta/ T
)
FILE_FORMAT = (
    FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
)
PATTERN = '.*menu_item_prices_delta_[A-Za-z0-9_-]+[.]csv'
ON_ERROR = 'SKIP_FILE';


-- =====================================================
-- POST-DEPLOYMENT VERIFICATION
-- =====================================================

SHOW PIPES LIKE '%_S3_SNOWPIPE'
IN SCHEMA ZEBRA_DB.RAW;

SELECT
    "name" AS PIPE_NAME,
    "notification_channel" AS SQS_CHANNEL,
    "definition" AS PIPE_DEFINITION
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));