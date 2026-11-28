-- Project: ZebraMart
-- Object: "ZEBRA_DB"."STAGING"."FOOD_CATEGORIES_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.STAGING.FOOD_CATEGORIES_VALIDATION_VW(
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
            PARTITION BY CATEGORY_ID
        ) AS ID_OCCURRENCES,

        ARRAY_CONSTRUCT_COMPACT(
            IFF(
                CATEGORY_ID IS NULL,
                'MISSING_ID', NULL
            ),

            IFF(
                CATEGORY_NAME IS NULL,
                'MISSING_NAME', NULL
            ),

            IFF(
                CATEGORY_STATUS IS NULL
                OR CATEGORY_STATUS NOT IN (
                    'ACTIVE', 'INACTIVE'
                ),
                'INVALID_STATUS', NULL
            ),

            IFF(
                COUNT(*) OVER (
                    PARTITION BY CATEGORY_ID
                ) > 1,
                'DUPLICATE_ID', NULL
            )
        ) AS ALL_ERRORS

    FROM STAGING.FOOD_CATEGORIES_STG F
)

SELECT
    *,
    CASE
        WHEN ARRAY_SIZE(ALL_ERRORS) > 0
        THEN 'QUARANTINE'
        ELSE 'PASS'
    END AS DQ_STATUS

FROM CHECKS;
