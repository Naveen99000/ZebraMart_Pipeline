-- Project: ZebraMart
-- Object: "ZEBRA_DB"."DELTA_WORK"."CUSTOMER_DELTA_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.DELTA_WORK.CUSTOMER_DELTA_VALIDATION_VW(
	CUSTOMER_ID,
	FIRST_NAME,
	LAST_NAME,
	EMAIL,
	MOBILE,
	CITY,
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

WITH BASE AS (
    SELECT
        S.*,

        COUNT(*) OVER (
            PARTITION BY BATCH_ID, CUSTOMER_ID
        ) AS ID_OCCURRENCES

    FROM ZEBRA_DB.DELTA_WORK.CUSTOMER_DELTA_SOURCE S
),

VALIDATION AS (
    SELECT
        B.*,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(
                CUSTOMER_ID IS NULL,
                'INVALID_ID',
                NULL
            ),

            IFF(
                ID_OCCURRENCES > 1,
                'DUPLICATE_CUSTOMER_ID',
                NULL
            ),

            IFF(
                EMAIL IS NULL
                OR NOT REGEXP_LIKE(
                    EMAIL,
                    '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}'
                ),
                'INVALID_EMAIL',
                NULL
            ),

            IFF(
                MOBILE IS NULL
                OR NOT REGEXP_LIKE(
                    MOBILE,
                    '[0-9]{10}'
                ),
                'INVALID_MOBILE',
                NULL
            ),

            IFF(
                CITY IS NULL,
                'MISSING_CITY',
                NULL
            )

        ) AS ALL_ERRORS

    FROM BASE B
)

SELECT
    V.*,

    SHA2(
        TO_JSON(
            ARRAY_CONSTRUCT(
                CUSTOMER_ID,
                FIRST_NAME,
                LAST_NAME,
                EMAIL,
                MOBILE,
                CITY
            )
        ),
        256
    ) AS SOURCE_RECORD_HASH,

    CASE
        WHEN ARRAY_SIZE(ALL_ERRORS) = 0
        THEN 'PASS'
        ELSE 'QUARANTINE'
    END AS DQ_STATUS

FROM VALIDATION V;
