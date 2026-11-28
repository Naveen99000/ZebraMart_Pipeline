-- Project: ZebraMart
-- Object: "ZEBRA_DB"."STAGING"."MENU_ITEM_PRICES_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.STAGING.MENU_ITEM_PRICES_VALIDATION_VW(
	PRICE_ID,
	MENU_ITEM_ID,
	RAW_PRICE_AMOUNT,
	PRICE_AMOUNT,
	CURRENCY_CODE,
	RAW_EFFECTIVE_FROM,
	EFFECTIVE_FROM,
	RAW_IS_CURRENT,
	IS_CURRENT,
	ID_OCCURRENCES,
	MENU_ITEM_FK_STATUS,
	ALL_ERRORS,
	DQ_STATUS
) as

WITH RAW_ITEM_IDS AS (
    SELECT DISTINCT
        NULLIF(TRIM(MENU_ITEM_ID), '') AS MENU_ITEM_ID
    FROM RAW.MENU_ITEMS_RAW
),

CHECKS AS (
    SELECT
        P.*,

        COUNT(*) OVER (
            PARTITION BY P.PRICE_ID
        ) AS ID_OCCURRENCES,

        CASE
            WHEN C.MENU_ITEM_ID IS NOT NULL
                THEN 'PARENT_VALID'

            WHEN R.MENU_ITEM_ID IS NOT NULL
                THEN 'PARENT_QUARANTINED'

            ELSE 'NOT_IN_RAW'
        END AS MENU_ITEM_FK_STATUS

    FROM STAGING.MENU_ITEM_PRICES_STG P

    LEFT JOIN CURATED.MENU_ITEMS C
        ON P.MENU_ITEM_ID = C.MENU_ITEM_ID

    LEFT JOIN RAW_ITEM_IDS R
        ON P.MENU_ITEM_ID = R.MENU_ITEM_ID
),

VALIDATION AS (
    SELECT
        *,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(
                PRICE_ID IS NULL,
                'MISSING_PRICE_ID', NULL
            ),

            IFF(
                ID_OCCURRENCES > 1,
                'DUPLICATE_PRICE_ID', NULL
            ),

            IFF(
                PRICE_AMOUNT IS NULL,
                'INVALID_PRICE', NULL
            ),

            IFF(
                PRICE_AMOUNT < 0,
                'NEGATIVE_PRICE', NULL
            ),

            IFF(
                CURRENCY_CODE IS NULL
                OR CURRENCY_CODE <> 'INR',
                'INVALID_CURRENCY', NULL
            ),

            IFF(
                EFFECTIVE_FROM IS NULL,
                'INVALID_DATE', NULL
            ),

            IFF(
                IS_CURRENT IS NULL,
                'INVALID_BOOLEAN', NULL
            ),

            IFF(
                MENU_ITEM_FK_STATUS = 'NOT_IN_RAW',
                'MENU_ITEM_NOT_IN_RAW', NULL
            ),

            IFF(
                MENU_ITEM_FK_STATUS = 'PARENT_QUARANTINED',
                'MENU_ITEM_QUARANTINED', NULL
            )

        ) AS ALL_ERRORS

    FROM CHECKS
)

SELECT
    *,

    CASE
        WHEN ARRAY_SIZE(ALL_ERRORS) = 0
            THEN 'PASS'
        ELSE 'QUARANTINE'
    END AS DQ_STATUS

FROM VALIDATION;
