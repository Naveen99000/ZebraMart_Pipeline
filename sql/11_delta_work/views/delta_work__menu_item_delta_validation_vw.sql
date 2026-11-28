-- Project: ZebraMart
-- Object: "ZEBRA_DB"."DELTA_WORK"."MENU_ITEM_DELTA_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.DELTA_WORK.MENU_ITEM_DELTA_VALIDATION_VW(
	MENU_ITEM_ID,
	RESTAURANT_ID,
	CATEGORY_ID,
	ITEM_NAME,
	FOOD_TYPE,
	ITEM_STATUS,
	BATCH_ID,
	SOURCE_VERSION,
	SOURCE_FILE_NAME,
	SOURCE_FILE_ROW_NUMBER,
	INGESTED_AT,
	ID_OCCURRENCES,
	ALL_ERRORS,
	SOURCE_RECORD_HASH,
	DQ_STATUS
) as

WITH FOOD_MAPPING AS (

    SELECT

        SOURCE_FOOD_TYPE,

        MIN(STANDARD_FOOD_TYPE)
            AS STANDARD_FOOD_TYPE

    FROM ZEBRA_DB.MASTER_DATA.FOOD_TYPE_MAPPING

    WHERE IS_ACTIVE = TRUE

    GROUP BY SOURCE_FOOD_TYPE

    HAVING COUNT(DISTINCT STANDARD_FOOD_TYPE) = 1

),

APPROVED_FOOD_TYPES AS (

    SELECT DISTINCT FOOD_TYPE_CODE

    FROM ZEBRA_DB.MASTER_DATA.FOOD_TYPE_MASTER

    WHERE IS_ACTIVE = TRUE

),

APPROVED_STATUSES AS (

    SELECT DISTINCT STATUS_CODE

    FROM ZEBRA_DB.MASTER_DATA.STATUS_MASTER

    WHERE ENTITY_TYPE = 'MENU_ITEMS'
      AND IS_ACTIVE = TRUE

),

CHECKS AS (

    SELECT

        S.MENU_ITEM_ID,
        S.RESTAURANT_ID,
        S.CATEGORY_ID,
        S.ITEM_NAME,

        COALESCE(
            FM.STANDARD_FOOD_TYPE,
            S.FOOD_TYPE
        ) AS FOOD_TYPE,

        S.ITEM_STATUS,

        S.BATCH_ID,
        S.SOURCE_VERSION,
        S.SOURCE_FILE_NAME,
        S.SOURCE_FILE_ROW_NUMBER,
        S.INGESTED_AT,

        COUNT(*) OVER (

            PARTITION BY

                S.BATCH_ID,
                S.MENU_ITEM_ID

        ) AS ID_OCCURRENCES,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(

                NULLIF(TRIM(S.MENU_ITEM_ID), '')
                    IS NULL,

                'MISSING_ITEM_ID', NULL

            ),

            IFF(

                NULLIF(TRIM(S.ITEM_NAME), '')
                    IS NULL,

                'MISSING_ITEM_NAME', NULL

            ),

            IFF(

                FM.STANDARD_FOOD_TYPE IS NULL

                OR FT.FOOD_TYPE_CODE IS NULL,

                'INVALID_FOOD_TYPE', NULL

            ),

            IFF(

                ST.STATUS_CODE IS NULL,

                'INVALID_ITEM_STATUS', NULL

            ),

            IFF(

                R.RESTAURANT_ID IS NULL,

                'RESTAURANT_NOT_FOUND', NULL

            ),

            IFF(

                R.RESTAURANT_ID IS NOT NULL

                AND R.IS_VALID IS DISTINCT FROM TRUE,

                'RESTAURANT_INVALID', NULL

            ),

            IFF(

                C.CATEGORY_ID IS NULL,

                'CATEGORY_NOT_FOUND', NULL

            ),

            IFF(

                C.CATEGORY_ID IS NOT NULL

                AND C.IS_VALID IS DISTINCT FROM TRUE,

                'CATEGORY_INVALID', NULL

            )

        ) AS FIELD_ERRORS

    FROM
        ZEBRA_DB.DELTA_WORK.MENU_ITEM_DELTA_SOURCE S

    LEFT JOIN FOOD_MAPPING FM

        ON UPPER(TRIM(S.FOOD_TYPE))
            = FM.SOURCE_FOOD_TYPE

    LEFT JOIN APPROVED_FOOD_TYPES FT

        ON FM.STANDARD_FOOD_TYPE
            = FT.FOOD_TYPE_CODE

    LEFT JOIN APPROVED_STATUSES ST

        ON S.ITEM_STATUS = ST.STATUS_CODE

    LEFT JOIN ZEBRA_DB.CURATED.RESTAURANTS R

        ON S.RESTAURANT_ID = R.RESTAURANT_ID

    LEFT JOIN ZEBRA_DB.CURATED.FOOD_CATEGORIES C

        ON S.CATEGORY_ID = C.CATEGORY_ID

),

VALIDATION AS (

    SELECT

        * EXCLUDE FIELD_ERRORS,

        ARRAY_CAT(

            FIELD_ERRORS,

            ARRAY_CONSTRUCT_COMPACT(

                IFF(

                    ID_OCCURRENCES > 1,

                    'DUPLICATE_ITEM_ID',

                    NULL

                )

            )

        ) AS ALL_ERRORS,

        SHA2(

            TO_JSON(

                ARRAY_CONSTRUCT(

                    MENU_ITEM_ID,
                    RESTAURANT_ID,
                    CATEGORY_ID,
                    ITEM_NAME,
                    FOOD_TYPE,
                    ITEM_STATUS

                )

            ),

            256

        ) AS SOURCE_RECORD_HASH

    FROM CHECKS

)

SELECT

    *,

    IFF(

        ARRAY_SIZE(ALL_ERRORS) = 0,

        'PASS',

        'QUARANTINE'

    ) AS DQ_STATUS

FROM VALIDATION;
