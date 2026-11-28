-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."MENU_ITEM_PRICES_DELTA_COMPATIBILITY_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.RAW.MENU_ITEM_PRICES_DELTA_COMPATIBILITY_VW(
	PRICE_ID,
	MENU_ITEM_ID,
	PRICE_AMOUNT,
	CURRENCY_CODE,
	EFFECTIVE_FROM,
	IS_CURRENT,
	SOURCE_VERSION,
	BATCH_ID,
	SOURCE_FILE_NAME,
	SOURCE_FILE_ROW_NUMBER,
	SOURCE_FILE_CONTENT_KEY,
	SOURCE_RECORD_HASH,
	INGESTED_AT,
	PARSED_SOURCE_VERSION,
	INGESTION_ERRORS,
	COMPATIBILITY_STATUS
) as

WITH PARSED AS (

    SELECT

        R.*,

        TRY_TO_NUMBER(
            SOURCE_VERSION,
            38,
            0
        ) AS PARSED_SOURCE_VERSION

    FROM ZEBRA_DB.RAW.MENU_ITEM_PRICES_DELTA_RAW R

),

CHECKS AS (

    SELECT

        *,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(

                SOURCE_VERSION IS NULL

                OR NOT REGEXP_LIKE(
                    SOURCE_VERSION,
                    '^[0-9]+$'
                )

                OR PARSED_SOURCE_VERSION IS NULL

                OR PARSED_SOURCE_VERSION <= 0,

                'INVALID_SOURCE_VERSION',

                NULL

            ),

            IFF(
                LENGTH(PRICE_ID) > 20,
                'PRICE_ID_LENGTH_EXCEEDED',
                NULL
            ),

            IFF(
                LENGTH(MENU_ITEM_ID) > 20,
                'MENU_ITEM_ID_LENGTH_EXCEEDED',
                NULL
            )

        ) AS INGESTION_ERRORS

    FROM PARSED

)

SELECT

    *,

    IFF(

        ARRAY_SIZE(INGESTION_ERRORS) = 0,

        'COMPATIBLE',

        'INCOMPATIBLE'

    ) AS COMPATIBILITY_STATUS

FROM CHECKS;
