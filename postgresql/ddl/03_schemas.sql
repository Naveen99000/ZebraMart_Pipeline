-- ============================================================
-- ZEBRAMART - POSTGRESQL SCHEMA BOOTSTRAP
-- File: 03_schemas.sql
-- Target database: zebramart_db
-- Execution: Authorized deployment administrator only
-- ============================================================

BEGIN;


-- Execute object creation under the ownership role.

SET LOCAL ROLE zebramart_owner;


-- Business source schema

CREATE SCHEMA source
    AUTHORIZATION zebramart_owner;


-- Transactional CDC schema

CREATE SCHEMA cdc
    AUTHORIZATION zebramart_owner;


-- Extraction control schema

CREATE SCHEMA control
    AUTHORIZATION zebramart_owner;


-- Remove default public schema access.

REVOKE ALL ON SCHEMA source FROM PUBLIC;

REVOKE ALL ON SCHEMA cdc FROM PUBLIC;

REVOKE ALL ON SCHEMA control FROM PUBLIC;


-- Application role can access the source schema.

GRANT USAGE ON SCHEMA source
TO zebramart_app;


-- ETL role requires access to all pipeline schemas.

GRANT USAGE ON SCHEMA source
TO zebramart_etl;

GRANT USAGE ON SCHEMA cdc
TO zebramart_etl;

GRANT USAGE ON SCHEMA control
TO zebramart_etl;


-- Explicitly restrict application access
-- to internal pipeline schemas.

REVOKE ALL ON SCHEMA cdc
FROM zebramart_app;

REVOKE ALL ON SCHEMA control
FROM zebramart_app;


COMMIT;


-- Deployment notes:
--
-- Table-level permissions are configured later
-- through 10_permissions.sql.
--
-- Schema USAGE does not automatically grant
-- SELECT, INSERT, UPDATE or DELETE permissions.