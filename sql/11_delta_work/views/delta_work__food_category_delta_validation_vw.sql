-- Project: ZebraMart
-- Object: "ZEBRA_DB"."DELTA_WORK"."FOOD_CATEGORY_DELTA_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.DELTA_WORK.FOOD_CATEGORY_DELTA_VALIDATION_VW(
	CATEGORY_ID,
	CATEGORY_NAME,
	CATEGORY_DESCRIPTION,
	CATEGORY_STATUS,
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

WITH VALID_STATUSES AS (

    SELECT DISTINCT STATUS_CODE

    FROM ZEBRA_DB.MASTER_DATA.STATUS_MASTER

    WHERE ENTITY_TYPE = 'FOOD_CATEGORIES'
      AND IS_ACTIVE = TRUE

),

CHECKS AS (

    SELECT

        F.*,

        COUNT(*) OVER (

            PARTITION BY
                F.BATCH_ID,
                F.CATEGORY_ID

        ) AS ID_OCCURRENCES,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(
                NULLIF(TRIM(F.CATEGORY_ID), '') IS NULL,
                'MISSING_ID',
                NULL
            ),

            IFF(
                NULLIF(TRIM(F.CATEGORY_NAME), '') IS NULL,
                'MISSING_NAME',
                NULL
            ),

            IFF(
                S.STATUS_CODE IS NULL,
                'INVALID_STATUS',
                NULL
            ),

            IFF(

                COUNT(*) OVER (

                    PARTITION BY
                        F.BATCH_ID,
                        F.CATEGORY_ID

                ) > 1,

                'DUPLICATE_ID',
                NULL

            )

        ) AS ALL_ERRORS,

        SHA2(

            TO_JSON(

                ARRAY_CONSTRUCT(

                    F.CATEGORY_ID,
                    F.CATEGORY_NAME,
                    F.CATEGORY_DESCRIPTION,
                    F.CATEGORY_STATUS

                )

            ),

            256

        ) AS SOURCE_RECORD_HASH

    FROM
        ZEBRA_DB.DELTA_WORK.FOOD_CATEGORY_DELTA_SOURCE F

    LEFT JOIN VALID_STATUSES S

        ON F.CATEGORY_STATUS = S.STATUS_CODE

)

SELECT

    *,

    CASE

        WHEN ARRAY_SIZE(ALL_ERRORS) > 0
        THEN 'QUARANTINE'

        ELSE 'PASS'

    END AS DQ_STATUS

FROM CHECKS;
