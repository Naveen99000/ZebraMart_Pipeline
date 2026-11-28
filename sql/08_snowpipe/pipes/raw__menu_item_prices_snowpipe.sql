-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."MENU_ITEM_PRICES_SNOWPIPE"
-- Type: PIPE
-- Reference DDL: review before deployment

create or replace pipe ZEBRA_DB.RAW.MENU_ITEM_PRICES_SNOWPIPE auto_ingest=false comment='ZebraMart menu item price incremental ingestion through Snowpipe REST API' as COPY INTO ZEBRA_DB.RAW.MENU_ITEM_PRICES_SNOWPIPE_LANDING (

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

    FROM @ZEBRA_DB.RAW.SNOWPIPE_STAGE/menu_item_prices_delta/ T

)

FILE_FORMAT = (
    FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
)

PATTERN = '.*menu_item_prices_delta_[A-Za-z0-9_-]+[.]csv'

ON_ERROR = 'SKIP_FILE';
