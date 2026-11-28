-- Project: ZebraMart
-- Object: "ZEBRA_DB"."STAGING"."CUSTOMERS_VALIDATION_V2_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.STAGING.CUSTOMERS_VALIDATION_V2_VW(
	CUSTOMER_ID,
	FIRST_NAME,
	LAST_NAME,
	EMAIL,
	MOBILE,
	CITY,
	ID_OCCURRENCES,
	ALL_ERRORS,
	DQ_STATUS
) as

WITH CHECKS AS (
    SELECT
        C.*,

        COUNT(*) OVER (
            PARTITION BY CUSTOMER_ID
        ) AS ID_OCCURRENCES

    FROM STAGING.CUSTOMERS_STG C
),

VALIDATION AS (
    SELECT
        *,

        ARRAY_CONSTRUCT_COMPACT(
            IFF(
                CUSTOMER_ID IS NULL,
                'INVALID_ID', NULL
            ),

            IFF(
                ID_OCCURRENCES > 1,
                'DUPLICATE_CUSTOMER_ID', NULL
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
                MOBILE IS NULL
                OR NOT REGEXP_LIKE(
                    MOBILE,
                    '[0-9]{10}'
                ),
                'INVALID_MOBILE', NULL
            ),

            IFF(
                CITY IS NULL,
                'MISSING_CITY', NULL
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
