-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."FOOD_CATEGORIES_DELTA_COMPATIBILITY_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.RAW.FOOD_CATEGORIES_DELTA_COMPATIBILITY_VW(
	CATEGORY_ID,
	CATEGORY_NAME,
	CATEGORY_DESCRIPTION,
	CATEGORY_STATUS,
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
                    SOURCE_VERSION, '^[0-9]+$'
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

            IFF(
                LENGTH(CATEGORY_ID) > 20,
                'CATEGORY_ID_TOO_LONG',
                NULL
            ),

            IFF(
                LENGTH(CATEGORY_NAME) > 150,
                'CATEGORY_NAME_TOO_LONG',
                NULL
            ),

            IFF(
                LENGTH(CATEGORY_DESCRIPTION) > 500,
                'CATEGORY_DESCRIPTION_TOO_LONG',
                NULL
            ),

            IFF(
                LENGTH(CATEGORY_STATUS) > 30,
                'CATEGORY_STATUS_TOO_LONG',
                NULL
            )

        ) AS INGESTION_ERRORS

    FROM ZEBRA_DB.RAW.FOOD_CATEGORIES_DELTA_RAW R

)

SELECT

    *,

    CASE

        WHEN ARRAY_SIZE(INGESTION_ERRORS) > 0
        THEN 'INCOMPATIBLE'

        ELSE 'COMPATIBLE'

    END AS COMPATIBILITY_STATUS

FROM CHECKS;
