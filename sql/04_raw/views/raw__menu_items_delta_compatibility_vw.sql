-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."MENU_ITEMS_DELTA_COMPATIBILITY_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.RAW.MENU_ITEMS_DELTA_COMPATIBILITY_VW(
	MENU_ITEM_ID,
	RESTAURANT_ID,
	CATEGORY_ID,
	ITEM_NAME,
	FOOD_TYPE,
	ITEM_STATUS,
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

WITH CHECKS AS (

    SELECT

        R.*,

        TRY_TO_NUMBER(
            SOURCE_VERSION, 38, 0
        ) AS PARSED_SOURCE_VERSION,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(

                SOURCE_VERSION IS NULL

                OR NOT REGEXP_LIKE(
                    TRIM(SOURCE_VERSION),
                    '[0-9]+'
                )

                OR TRY_TO_NUMBER(
                    SOURCE_VERSION, 38, 0
                ) IS NULL

                OR TRY_TO_NUMBER(
                    SOURCE_VERSION, 38, 0
                ) <= 0,

                'INVALID_SOURCE_VERSION',

                NULL

            ),

            IFF(LENGTH(MENU_ITEM_ID) > 20,
                'MENU_ITEM_ID_TOO_LONG', NULL),

            IFF(LENGTH(RESTAURANT_ID) > 20,
                'RESTAURANT_ID_TOO_LONG', NULL),

            IFF(LENGTH(CATEGORY_ID) > 20,
                'CATEGORY_ID_TOO_LONG', NULL),

            IFF(LENGTH(ITEM_NAME) > 150,
                'ITEM_NAME_TOO_LONG', NULL),

            IFF(LENGTH(FOOD_TYPE) > 50,
                'FOOD_TYPE_TOO_LONG', NULL),

            IFF(LENGTH(ITEM_STATUS) > 30,
                'ITEM_STATUS_TOO_LONG', NULL)

        ) AS INGESTION_ERRORS

    FROM ZEBRA_DB.RAW.MENU_ITEMS_DELTA_RAW R

)

SELECT

    *,

    IFF(

        ARRAY_SIZE(INGESTION_ERRORS) = 0,

        'COMPATIBLE',

        'INCOMPATIBLE'

    ) AS COMPATIBILITY_STATUS

FROM CHECKS;
