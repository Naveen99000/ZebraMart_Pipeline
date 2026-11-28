-- ============================================================
-- ZEBRAMART - POSTGRESQL DATABASE BOOTSTRAP
-- File: 02_database.sql
-- Target database: postgres
-- Execution: Authorized deployment administrator only
-- ============================================================

-- CREATE DATABASE must execute outside a transaction.

CREATE DATABASE zebramart_db
    WITH
    OWNER = zebramart_owner
    ENCODING = 'UTF8'
    TEMPLATE = template0;


-- Remove default public database access.

REVOKE ALL PRIVILEGES
ON DATABASE zebramart_db
FROM PUBLIC;


-- Allow authorized service roles to connect.

GRANT CONNECT
ON DATABASE zebramart_db
TO zebramart_app;


GRANT CONNECT
ON DATABASE zebramart_db
TO zebramart_etl;


-- Standardize database timezone.

ALTER DATABASE zebramart_db
SET timezone TO 'UTC';


-- Deployment notes:
--
-- 1. Do not execute inside BEGIN / COMMIT.
-- 2. Skip database creation if the company provides
--    an existing approved database, and review
--    the remaining ownership and access requirements.
-- 3. Verify administrator permissions before execution.