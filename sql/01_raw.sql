-- =====================================================================
-- 01_raw.sql : database setup and RAW layer checks
-- The two CSVs from extract/extract_my_hospital.py were loaded with
-- Snowsight "Load data into a Table" into SAHPW.RAW.
-- Run all: Ctrl+A, then Run.
-- =====================================================================

-- Warehouse cost controls (trial credits)
ALTER WAREHOUSE COMPUTE_WH SET
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

-- Database and layers
CREATE DATABASE IF NOT EXISTS SAHPW;
CREATE SCHEMA IF NOT EXISTS SAHPW.RAW;       -- data exactly as received
CREATE SCHEMA IF NOT EXISTS SAHPW.STAGING;   -- cleaned and typed
CREATE SCHEMA IF NOT EXISTS SAHPW.MART;      -- star schema for reporting

-- The first upload landed in PUBLIC; moved to RAW:
-- ALTER TABLE SAHPW.PUBLIC.ED_WAITS RENAME TO SAHPW.RAW.ED_WAITS;

-- Completeness checks against the extract
SELECT COUNT(*) AS ed_waits_rows        FROM SAHPW.RAW.ED_WAITS;         -- expect 45,210
SELECT COUNT(*) AS reporting_units_rows FROM SAHPW.RAW.REPORTING_UNITS;  -- expect 1,430
