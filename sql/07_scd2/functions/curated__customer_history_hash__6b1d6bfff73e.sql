-- Project: ZebraMart
-- Object: "ZEBRA_DB"."CURATED"."CUSTOMER_HISTORY_HASH"(VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BOOLEAN)
-- Type: FUNCTION
-- Reference DDL: review before deployment

CREATE OR REPLACE FUNCTION ZEBRA_DB.CURATED.CUSTOMER_HISTORY_HASH("P_FIRST_NAME" VARCHAR, "P_LAST_NAME" VARCHAR, "P_EMAIL" VARCHAR, "P_MOBILE" VARCHAR, "P_CITY" VARCHAR, "P_IS_VALID" BOOLEAN)
RETURNS VARCHAR(64)
LANGUAGE SQL
AS '

    SHA2(

        TO_JSON(

            ARRAY_CONSTRUCT(

                P_FIRST_NAME,

                P_LAST_NAME,

                P_EMAIL,

                P_MOBILE,

                P_CITY,

                P_IS_VALID

            )

        ),

        256

    )

';
