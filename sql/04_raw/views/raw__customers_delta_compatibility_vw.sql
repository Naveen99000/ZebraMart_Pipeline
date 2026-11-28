-- Project: ZebraMart
-- Object: "ZEBRA_DB"."RAW"."CUSTOMERS_DELTA_COMPATIBILITY_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.RAW.CUSTOMERS_DELTA_COMPATIBILITY_VW(
	CUSTOMER_ID,
	FIRST_NAME,
	LAST_NAME,
	EMAIL,
	MOBILE,
	CITY,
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

WITH VALIDATION AS (

    SELECT
        R.*,

        TRY_TO_NUMBER(
            SOURCE_VERSION, 38, 0
        ) AS PARSED_SOURCE_VERSION,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(
                SOURCE_VERSION IS NULL
                OR NOT REGEXP_LIKE(
                    SOURCE_VERSION, '[0-9]+'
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
                LENGTH(CUSTOMER_ID) > 20,
                'CUSTOMER_ID_LENGTH_EXCEEDED',
                NULL
            ),

            IFF(
                LENGTH(FIRST_NAME) > 100,
                'FIRST_NAME_LENGTH_EXCEEDED',
                NULL
            ),

            IFF(
                LENGTH(LAST_NAME) > 100,
                'LAST_NAME_LENGTH_EXCEEDED',
                NULL
            ),

            IFF(
                LENGTH(EMAIL) > 150,
                'EMAIL_LENGTH_EXCEEDED',
                NULL
            ),

            IFF(
                LENGTH(MOBILE) > 20,
                'MOBILE_LENGTH_EXCEEDED',
                NULL
            ),

            IFF(
                LENGTH(CITY) > 100,
                'CITY_LENGTH_EXCEEDED',
                NULL
            )

        ) AS INGESTION_ERRORS

    FROM ZEBRA_DB.RAW.CUSTOMERS_DELTA_RAW R

)

SELECT
    V.*,

    CASE
        WHEN ARRAY_SIZE(INGESTION_ERRORS) = 0
        THEN 'COMPATIBLE'
        ELSE 'INCOMPATIBLE'
    END AS COMPATIBILITY_STATUS

FROM VALIDATION V;
