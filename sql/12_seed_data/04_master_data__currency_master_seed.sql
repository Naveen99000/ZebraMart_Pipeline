-- Project: ZebraMart
-- Seed table: ZEBRA_DB.MASTER_DATA.CURRENCY_MASTER
-- Expected records: 1
-- Intended for an empty deployment target.
-- Do not execute against populated tables.

EXECUTE IMMEDIATE $$
DECLARE
    V_COUNT NUMBER;
    E_NOT_EMPTY EXCEPTION (-20001, 'Seed target is not empty');
BEGIN
    SELECT COUNT(*) INTO :V_COUNT FROM ZEBRA_DB.MASTER_DATA.CURRENCY_MASTER;

    IF (V_COUNT <> 0) THEN
        RAISE E_NOT_EMPTY;
    END IF;

    BEGIN TRANSACTION;

    INSERT INTO ZEBRA_DB.MASTER_DATA.CURRENCY_MASTER
        ("CURRENCY_CODE", "CURRENCY_NAME", "CURRENCY_SYMBOL", "IS_ACTIVE", "CREATED_AT")
    SELECT 'INR', 'Indian Rupee', '₹', TRUE, TO_TIMESTAMP_NTZ('2026-11-22 04:20:33.612000');

    COMMIT;
EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RAISE;
END;
$$;
