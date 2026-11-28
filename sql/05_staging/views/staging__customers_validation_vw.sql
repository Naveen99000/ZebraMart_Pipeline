-- Project: ZebraMart
-- Object: "ZEBRA_DB"."STAGING"."CUSTOMERS_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.STAGING.CUSTOMERS_VALIDATION_VW(
	CUSTOMER_ID,
	FIRST_NAME,
	LAST_NAME,
	EMAIL,
	MOBILE,
	CITY,
	ID_OCCURRENCES,
	FIELD_STATUS,
	DQ_STATUS
) as
WITH CUSTOMER_CHECKS AS (
    SELECT
        C.*,

        COUNT(*) OVER (
            PARTITION BY CUSTOMER_ID
        ) AS ID_OCCURRENCES,

        CASE
            WHEN CUSTOMER_ID IS NULL THEN 'INVALID_ID'
            WHEN EMAIL IS NULL
              OR NOT REGEXP_LIKE(
                  EMAIL,
                  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}'
              ) THEN 'INVALID_EMAIL'
            WHEN MOBILE IS NULL
              OR NOT REGEXP_LIKE(MOBILE, '[0-9]{10}')
              THEN 'INVALID_MOBILE'
            WHEN CITY IS NULL THEN 'MISSING_CITY'
            ELSE 'VALID'
        END AS FIELD_STATUS

    FROM STAGING.CUSTOMERS_STG C
)
SELECT
    *,
    CASE
        WHEN ID_OCCURRENCES > 1 THEN 'DUPLICATE_REVIEW'
        WHEN FIELD_STATUS <> 'VALID' THEN 'REJECT'
        ELSE 'PASS'
    END AS DQ_STATUS
FROM CUSTOMER_CHECKS;
