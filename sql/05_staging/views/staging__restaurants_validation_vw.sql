-- Project: ZebraMart
-- Object: "ZEBRA_DB"."STAGING"."RESTAURANTS_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.STAGING.RESTAURANTS_VALIDATION_VW(
	RESTAURANT_ID,
	RESTAURANT_NAME,
	OWNER_NAME,
	EMAIL,
	CITY,
	RESTAURANT_STATUS,
	ID_OCCURRENCES,
	FIELD_ERRORS,
	ALL_ERRORS,
	DQ_STATUS
) as

WITH CHECKS AS (
    SELECT
        R.*,

        COUNT(*) OVER (
            PARTITION BY RESTAURANT_ID
        ) AS ID_OCCURRENCES,

        ARRAY_CONSTRUCT_COMPACT(
            IFF(
                RESTAURANT_ID IS NULL,
                'MISSING_ID', NULL
            ),

            IFF(
                RESTAURANT_NAME IS NULL,
                'MISSING_NAME', NULL
            ),

            IFF(
                EMAIL IS NULL
                OR NOT REGEXP_LIKE(
                    EMAIL,
                    '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}'
                ),
                'INVALID_EMAIL', NULL
            ),

            IFF(
                CITY IS NULL,
                'MISSING_CITY', NULL
            ),

            IFF(
                RESTAURANT_STATUS IS NULL
                OR RESTAURANT_STATUS NOT IN (
                    'ACTIVE', 'INACTIVE'
                ),
                'INVALID_STATUS', NULL
            )
        ) AS FIELD_ERRORS

    FROM STAGING.RESTAURANTS_STG R
),

VALIDATION AS (
    SELECT
        *,
        ARRAY_APPEND(
            FIELD_ERRORS,
            IFF(
                ID_OCCURRENCES > 1,
                'DUPLICATE_ID',
                NULL
            )
        ) AS ALL_ERRORS
    FROM CHECKS
)

SELECT
    *,
    CASE
        WHEN ARRAY_SIZE(FIELD_ERRORS) > 0
          OR ID_OCCURRENCES > 1
        THEN 'QUARANTINE'
        ELSE 'PASS'
    END AS DQ_STATUS
FROM VALIDATION;
