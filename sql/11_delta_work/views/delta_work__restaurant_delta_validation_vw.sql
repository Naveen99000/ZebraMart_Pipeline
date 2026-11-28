-- Project: ZebraMart
-- Object: "ZEBRA_DB"."DELTA_WORK"."RESTAURANT_DELTA_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.DELTA_WORK.RESTAURANT_DELTA_VALIDATION_VW(
	RESTAURANT_ID,
	RESTAURANT_NAME,
	OWNER_NAME,
	EMAIL,
	CITY,
	RESTAURANT_STATUS,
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
        R.*,

        COUNT(*) OVER (
            PARTITION BY BATCH_ID, RESTAURANT_ID
        ) AS ID_OCCURRENCES

    FROM ZEBRA_DB.DELTA_WORK.RESTAURANT_DELTA_SOURCE R

),

VALIDATION AS (

    SELECT
        B.*,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(
                NULLIF(TRIM(B.RESTAURANT_ID), '') IS NULL,
                'MISSING_ID', NULL
            ),

            IFF(
                NULLIF(TRIM(B.RESTAURANT_NAME), '') IS NULL,
                'MISSING_NAME', NULL
            ),

            IFF(
                B.EMAIL IS NULL
                OR NOT REGEXP_LIKE(
                    B.EMAIL,
                    '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}'
                ),
                'INVALID_EMAIL', NULL
            ),

            IFF(
                NULLIF(TRIM(B.CITY), '') IS NULL,
                'MISSING_CITY', NULL
            ),

            IFF(
                S.STATUS_CODE IS NULL,
                'INVALID_STATUS', NULL
            ),

            IFF(
                B.ID_OCCURRENCES > 1,
                'DUPLICATE_ID', NULL
            )

        ) AS ALL_ERRORS

    FROM BASE B

    LEFT JOIN (

        SELECT DISTINCT STATUS_CODE

        FROM ZEBRA_DB.MASTER_DATA.STATUS_MASTER

        WHERE ENTITY_TYPE = 'RESTAURANTS'
          AND IS_ACTIVE = TRUE

    ) S

        ON B.RESTAURANT_STATUS = S.STATUS_CODE

)

SELECT
    V.*,

    SHA2(
        TO_JSON(
            ARRAY_CONSTRUCT(
                RESTAURANT_ID,
                RESTAURANT_NAME,
                OWNER_NAME,
                EMAIL,
                CITY,
                RESTAURANT_STATUS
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
