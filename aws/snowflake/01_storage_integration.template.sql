-- Project: ZebraMart
-- Environment: DEV
-- Status: Deployment template only
-- Prerequisite: Approved AWS IAM role and S3 bucket

USE ROLE ACCOUNTADMIN;

CREATE STORAGE INTEGRATION IF NOT EXISTS
    ZEBRAMART_S3_INTEGRATION

    TYPE = EXTERNAL_STAGE

    STORAGE_PROVIDER = 'S3'

    ENABLED = FALSE

    STORAGE_AWS_ROLE_ARN =
        'arn:aws:iam::<AWS_ACCOUNT_ID>:role/ZebraMartSnowflakeStorageRole'

    STORAGE_ALLOWED_LOCATIONS = (
        's3://<BUCKET_NAME>/inbound/'
    )

    COMMENT = 'ZebraMart AWS S3 ingestion integration';


-- Retrieve Snowflake-managed IAM identity
-- and external ID for the AWS trust policy.

DESC STORAGE INTEGRATION
    ZEBRAMART_S3_INTEGRATION;


-- Execute only after configuring and approving
-- the AWS IAM trust relationship.

-- ALTER STORAGE INTEGRATION
--     ZEBRAMART_S3_INTEGRATION
--     SET ENABLED = TRUE;