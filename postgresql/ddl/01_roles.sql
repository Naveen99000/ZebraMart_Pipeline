-- ============================================================
-- ZEBRAMART - POSTGRESQL ROLE BOOTSTRAP
-- File: 01_roles.sql
-- Target database: postgres
-- Execution: Authorized deployment administrator only
-- ============================================================

BEGIN;

-- Database object ownership role

CREATE ROLE zebramart_owner
    NOLOGIN
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS;


-- Application service role

CREATE ROLE zebramart_app
    LOGIN
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS;


-- ETL service role

CREATE ROLE zebramart_etl
    LOGIN
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS;

COMMIT;


-- Deployment notes:
--
-- 1. Provision service credentials separately.
-- 2. Never hardcode passwords in this script.
-- 3. The authorized deployment administrator must
--    have the required membership and SET ROLE
--    permissions for zebramart_owner.
-- 4. Do not grant the owner role to application
--    or ETL service roles.
-- 5. Review existing roles before deployment.