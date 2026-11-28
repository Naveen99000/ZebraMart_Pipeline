-- Project: ZebraMart
-- AWS Snowpipe channel registration
-- AWS channel remains disabled until integration testing.

USE ROLE ACCOUNTADMIN;
USE DATABASE ZEBRA_DB;
USE SCHEMA CONTROL;


MERGE INTO
    ZEBRA_DB.CONTROL.SNOWPIPE_INGESTION_CONFIG T

USING (

    SELECT
        COLUMN1::VARCHAR AS SOURCE_TABLE,
        'AWS_S3' AS INGESTION_CHANNEL,

        'ZEBRA_DB.RAW.' ||
            COLUMN1 || '_S3_SNOWPIPE'
            AS PIPE_NAME,

        'ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE'
            AS STAGE_NAME,

        COLUMN2::VARCHAR AS STAGE_DIRECTORY,

        'ZEBRA_DB.RAW.' ||
            COLUMN1 || '_S3_LANDING'
            AS LANDING_TABLE

    FROM VALUES

        ('CUSTOMERS', 'customers_delta'),

        ('RESTAURANTS', 'restaurants_delta'),

        ('FOOD_CATEGORIES', 'food_categories_delta'),

        ('MENU_ITEMS', 'menu_items_delta'),

        ('MENU_ITEM_PRICES', 'menu_item_prices_delta')

) S

ON T.SOURCE_TABLE = S.SOURCE_TABLE

AND T.INGESTION_CHANNEL = S.INGESTION_CHANNEL


WHEN NOT MATCHED THEN

INSERT (

    SOURCE_TABLE,
    INGESTION_CHANNEL,
    PIPE_NAME,
    STAGE_NAME,
    STAGE_DIRECTORY,
    LANDING_TABLE,
    IS_ACTIVE,
    CREATED_AT,
    UPDATED_AT

)

VALUES (

    S.SOURCE_TABLE,
    S.INGESTION_CHANNEL,
    S.PIPE_NAME,
    S.STAGE_NAME,
    S.STAGE_DIRECTORY,
    S.LANDING_TABLE,
    FALSE,
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP()

);