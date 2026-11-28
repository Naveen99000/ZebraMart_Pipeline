-- Project: ZebraMart
-- Object: "ZEBRA_DB"."DELTA_WORK"."MENU_ITEM_PRICE_DELTA_VALIDATION_VW"
-- Type: VIEW
-- Reference DDL: review before deployment

create or replace view ZEBRA_DB.DELTA_WORK.MENU_ITEM_PRICE_DELTA_VALIDATION_VW(
	PRICE_ID,
	MENU_ITEM_ID,
	RAW_PRICE_AMOUNT,
	PRICE_AMOUNT,
	CURRENCY_CODE,
	RAW_EFFECTIVE_FROM,
	EFFECTIVE_FROM,
	RAW_IS_CURRENT,
	IS_CURRENT,
	BATCH_ID,
	SOURCE_VERSION,
	SOURCE_FILE_NAME,
	SOURCE_FILE_ROW_NUMBER,
	INGESTED_AT,
	ID_OCCURRENCES,
	SOURCE_RECORD_HASH,
	ALL_ERRORS,
	DQ_STATUS
) as

WITH APPROVED_CURRENCIES AS (

    SELECT DISTINCT CURRENCY_CODE

    FROM ZEBRA_DB.MASTER_DATA.CURRENCY_MASTER

    WHERE IS_ACTIVE = TRUE

),

PARSED AS (

    SELECT

        S.PRICE_ID,
        S.MENU_ITEM_ID,

        S.PRICE_AMOUNT AS RAW_PRICE_AMOUNT,

        TRY_TO_DECIMAL(
            TRIM(S.PRICE_AMOUNT), 10, 2
        ) AS PRICE_AMOUNT,

        UPPER(TRIM(S.CURRENCY_CODE))
            AS CURRENCY_CODE,

        S.EFFECTIVE_FROM AS RAW_EFFECTIVE_FROM,

        CASE

            WHEN REGEXP_LIKE(
                TRIM(S.EFFECTIVE_FROM),
                '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            )

            THEN TRY_TO_DATE(
                TRIM(S.EFFECTIVE_FROM),
                'YYYY-MM-DD'
            )

        END AS EFFECTIVE_FROM,

        S.IS_CURRENT AS RAW_IS_CURRENT,

        TRY_TO_BOOLEAN(
            TRIM(S.IS_CURRENT)
        ) AS IS_CURRENT,

        S.BATCH_ID,
        S.SOURCE_VERSION,
        S.SOURCE_FILE_NAME,
        S.SOURCE_FILE_ROW_NUMBER,
        S.INGESTED_AT,

        COUNT(*) OVER (

            PARTITION BY
                S.BATCH_ID,
                S.PRICE_ID

        ) AS ID_OCCURRENCES

    FROM
        ZEBRA_DB.DELTA_WORK.MENU_ITEM_PRICE_DELTA_SOURCE S

),

PAYLOAD_CHECKS AS (

    SELECT

        P.*,

        ARRAY_CONSTRUCT_COMPACT(

            IFF(
                NULLIF(TRIM(PRICE_ID), '') IS NULL,
                'MISSING_PRICE_ID', NULL
            ),

            IFF(
                PRICE_AMOUNT IS NULL

                OR NOT COALESCE(
                    REGEXP_LIKE(
                        TRIM(RAW_PRICE_AMOUNT),
                        '^[+-]?[0-9]+([.][0-9]+)?$'
                    ),
                    FALSE
                ),

                'INVALID_PRICE', NULL
            ),

            IFF(
                REGEXP_LIKE(
                    TRIM(RAW_PRICE_AMOUNT),
                    '^[+-]?[0-9]+[.][0-9]{3,}$'
                ),
                'INVALID_PRICE_PRECISION', NULL
            ),

            IFF(
                PRICE_AMOUNT < 0,
                'NEGATIVE_PRICE', NULL
            ),

            IFF(
                PRICE_AMOUNT = 0,
                'ZERO_PRICE', NULL
            ),

            IFF(
                EFFECTIVE_FROM IS NULL,
                'INVALID_DATE', NULL
            ),

            IFF(
                IS_CURRENT IS NULL,
                'INVALID_BOOLEAN', NULL
            )

        ) AS PAYLOAD_ERRORS

    FROM PARSED P

),

HASHED AS (

    SELECT

        P.*,

        CASE

            WHEN ARRAY_SIZE(PAYLOAD_ERRORS) = 0

            THEN SHA2(

                TO_JSON(

                    ARRAY_CONSTRUCT(
                        PRICE_ID,
                        MENU_ITEM_ID,
                        PRICE_AMOUNT::NUMBER(10,2),
                        CURRENCY_CODE,

                        TO_CHAR(
                            EFFECTIVE_FROM,
                            'YYYY-MM-DD'
                        ),

                        IS_CURRENT::BOOLEAN
                    )

                ),

                256

            )

            ELSE SHA2(

                TO_JSON(

                    ARRAY_CONSTRUCT(
                        'INVALID_RECORD',
                        PRICE_ID,
                        MENU_ITEM_ID,
                        RAW_PRICE_AMOUNT,
                        CURRENCY_CODE,
                        RAW_EFFECTIVE_FROM,
                        RAW_IS_CURRENT
                    )

                ),

                256

            )

        END AS SOURCE_RECORD_HASH

    FROM PAYLOAD_CHECKS P

),

VALIDATED AS (

    SELECT

        H.* EXCLUDE (PAYLOAD_ERRORS),

        ARRAY_CAT(

            H.PAYLOAD_ERRORS,

            ARRAY_CONSTRUCT_COMPACT(

                IFF(
                    H.ID_OCCURRENCES > 1,
                    'DUPLICATE_PRICE_ID', NULL
                ),

                IFF(
                    C.CURRENCY_CODE IS NULL,
                    'INVALID_CURRENCY', NULL
                ),

                IFF(
                    M.MENU_ITEM_ID IS NULL,
                    'MENU_ITEM_NOT_FOUND', NULL
                ),

                IFF(
                    M.MENU_ITEM_ID IS NOT NULL

                    AND M.IS_VALID IS DISTINCT FROM TRUE,

                    'MENU_ITEM_INVALID', NULL
                )

            )

        ) AS ALL_ERRORS

    FROM HASHED H

    LEFT JOIN APPROVED_CURRENCIES C

        ON H.CURRENCY_CODE = C.CURRENCY_CODE

    LEFT JOIN ZEBRA_DB.CURATED.MENU_ITEMS M

        ON H.MENU_ITEM_ID = M.MENU_ITEM_ID

)

SELECT

    *,

    IFF(
        ARRAY_SIZE(ALL_ERRORS) = 0,
        'PASS',
        'QUARANTINE'
    ) AS DQ_STATUS

FROM VALIDATED;
