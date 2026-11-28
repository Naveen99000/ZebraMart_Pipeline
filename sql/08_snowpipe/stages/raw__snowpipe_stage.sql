-- Project: ZebraMart
-- Object type: STAGE
-- Source: DESC STAGE and SHOW STAGES
-- Method: Metadata reconstruction
-- Review before deployment

CREATE STAGE IF NOT EXISTS ZEBRA_DB.RAW.SNOWPIPE_STAGE
    FILE_FORMAT = (
        FORMAT_NAME = 'ZEBRA_DB.RAW.ZEBRA_CSV_FORMAT'
    )
    COPY_OPTIONS = (
        ON_ERROR = 'ABORT_STATEMENT'
        PURGE = FALSE
        RETURN_FAILED_ONLY = FALSE
        ENFORCE_LENGTH = TRUE
        TRUNCATECOLUMNS = FALSE
        FORCE = FALSE
    )
    DIRECTORY = (
        ENABLE = FALSE
    )
    COMMENT = 'Dedicated internal stage for ZebraCart Snowpipe ingestion';
