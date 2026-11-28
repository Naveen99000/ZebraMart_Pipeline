-- Project: ZebraMart
-- Object: "ZEBRA_DB"."STAGING"."FOOD_CATEGORIES_VALIDATION_V2_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.STAGING.FOOD_CATEGORIES_VALIDATION_V2_VW(
	CATEGORY_ID,
	CATEGORY_NAME,
	CATEGORY_DESCRIPTION,
	CATEGORY_STATUS,
	ID_OCCURRENCES,
	ALL_ERRORS,
	DQ_STATUS
) as

WITH CHECKS AS (
    SELECT
        F.*,

        COUNT(*) OVER (
            PARTITION BY F.CATEGORY_ID
        ) AS ID_OCCURRENCES,

        ARRAY_CONSTRUCT_COMPACT(
            IFF(
                F.CATEGORY_ID IS NULL,
                'MISSING_ID', NULL
            ),

            IFF(
                F.CATEGORY_NAME IS NULL,
                'MISSING_NAME', NULL
            ),

            IFF(
                S.STATUS_CODE IS NULL,
                'INVALID_STATUS', NULL
            ),

            IFF(
                COUNT(*) OVER (
                    PARTITION BY F.CATEGORY_ID
                ) > 1,
                'DUPLICATE_ID', NULL
            )
        ) AS ALL_ERRORS

    FROM STAGING.FOOD_CATEGORIES_STG F

    LEFT JOIN MASTER_DATA.STATUS_MASTER S
        ON S.ENTITY_TYPE = 'FOOD_CATEGORIES'
        AND F.CATEGORY_STATUS = S.STATUS_CODE
        AND S.IS_ACTIVE = TRUE
)

SELECT
    *,
    CASE
        WHEN ARRAY_SIZE(ALL_ERRORS) > 0
        THEN 'QUARANTINE'
        ELSE 'PASS'
    END AS DQ_STATUS

FROM CHECKS;
