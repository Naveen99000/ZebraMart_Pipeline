-- Project: ZebraMart
-- Environment: DEV
-- Prerequisite: Enabled and configured storage integration

USE ROLE ACCOUNTADMIN;

USE DATABASE ZEBRA_DB;

USE SCHEMA RAW;


CREATE STAGE IF NOT EXISTS
    ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE

    URL = 's3://<BUCKET_NAME>/inbound/'

    STORAGE_INTEGRATION = ZEBRAMART_S3_INTEGRATION

    FILE_FORMAT = (
        FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
    )

    COMMENT = 'ZebraMart AWS S3 external ingestion stage';


-- Inspect stage configuration.

DESC STAGE ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE;


-- Execute only after AWS access is configured.

-- LIST @ZEBRA_DB.RAW.ZEBRAMART_S3_STAGE;