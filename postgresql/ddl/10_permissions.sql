BEGIN;

SET LOCAL ROLE zebramart_owner;


-- ============================================
-- 1. REMOVE PUBLIC ACCESS
-- ============================================

REVOKE ALL PRIVILEGES
ON ALL TABLES IN SCHEMA source, cdc, control
FROM PUBLIC;

REVOKE ALL PRIVILEGES
ON ALL SEQUENCES IN SCHEMA source, cdc, control
FROM PUBLIC;

REVOKE ALL PRIVILEGES
ON ALL FUNCTIONS IN SCHEMA source, cdc, control
FROM PUBLIC;


-- ============================================
-- 2. RESET APP AND ETL TABLE PERMISSIONS
-- ============================================

REVOKE ALL PRIVILEGES
ON ALL TABLES IN SCHEMA source, cdc, control
FROM zebramart_app, zebramart_etl;

REVOKE ALL PRIVILEGES
ON ALL SEQUENCES IN SCHEMA source, cdc, control
FROM zebramart_app, zebramart_etl;


-- ============================================
-- 3. APPLICATION ROLE
-- ============================================

GRANT USAGE
ON SCHEMA source
TO zebramart_app;

GRANT SELECT, INSERT, UPDATE
ON ALL TABLES IN SCHEMA source
TO zebramart_app;

REVOKE ALL
ON SCHEMA cdc, control
FROM zebramart_app;


-- ============================================
-- 4. ETL ROLE - SOURCE AND CDC
-- ============================================

GRANT USAGE
ON SCHEMA source, cdc, control
TO zebramart_etl;

GRANT SELECT
ON ALL TABLES IN SCHEMA source
TO zebramart_etl;

GRANT SELECT
ON cdc.change_events
TO zebramart_etl;


-- ============================================
-- 5. ETL ROLE - EXTRACTION CONTROL
-- ============================================

GRANT SELECT, INSERT, UPDATE
ON control.extraction_batches
TO zebramart_etl;

GRANT SELECT, INSERT
ON control.extraction_batch_events
TO zebramart_etl;

GRANT SELECT, INSERT
ON control.event_acknowledgements
TO zebramart_etl;


-- ============================================
-- 6. ETL ROLE - MONITORING VIEWS
-- ============================================

GRANT SELECT
ON control.pending_events_vw,
   control.entity_extraction_status_vw,
   control.extraction_batch_status_vw
TO zebramart_etl;


-- ============================================
-- 7. DEFAULT FUNCTION SECURITY
-- ============================================

ALTER DEFAULT PRIVILEGES
FOR ROLE zebramart_owner
REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;


COMMIT;