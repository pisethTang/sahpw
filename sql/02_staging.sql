-- =====================================================================
-- 02_staging.sql : RAW -> STAGING
-- Clean, type and filter the raw data. One row in = one row out (no aggregation).
-- Run all: Ctrl+A, then Run.
-- =====================================================================

USE DATABASE SAHPW;

-- ---------------------------------------------------------------------
-- STAGING.ED_WAITS
-- Grain: reporting unit x measure x triage category x financial year
-- Business rules:
--   BR1  Keep only the 4 reporting levels used: Hospital, LHN, State, National
--        (Peer Group rows are excluded).
--   BR2  A suppressed value is UNKNOWN, not zero: value is set to NULL
--        and flagged with is_suppressed = TRUE.
--   BR3  Columns that are always empty in the source are dropped.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE STAGING.ED_WAITS AS
SELECT
    reporting_unit_code,
    reporting_unit_name,
    reporting_unit_type_code,
    mapped_state                                     AS state_code,
    measure_code,
    measure_name,
    units_name,
    COALESCE(reported_measure_category_code, 'ALL')  AS triage_code,
    COALESCE(reported_measure_category_name, 'All')  AS triage_name,
    TRY_TO_DATE(TO_VARCHAR(reporting_start_date))    AS period_start,
    TRY_TO_DATE(TO_VARCHAR(reporting_end_date))      AS period_end,
    suppression                                      AS suppression_code,
    suppression IS NOT NULL                          AS is_suppressed,                -- BR2
    IFF(suppression IS NULL,
        TRY_TO_DOUBLE(TO_VARCHAR(value)), NULL)      AS value,                        -- BR2
    caveat_footnotes
FROM RAW.ED_WAITS
WHERE reporting_unit_type_code IN ('H', 'LHN', 'S', 'NAT');                           -- BR1


-- ---------------------------------------------------------------------
-- STAGING.REPORTING_UNITS
-- Unpacks the JSON mapping column to find each hospital's LHN and state.
-- FLATTEN turns the JSON list into one row per mapping;
-- MAX(IFF(...)) then pivots those rows back into columns.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE STAGING.REPORTING_UNITS AS
WITH mappings AS (
    SELECT
        r.reporting_unit_code,
        f.value:map_type:mapped_reporting_unit_code::STRING             AS map_type,
        f.value:mapped_reporting_unit:reporting_unit_code::STRING       AS mapped_code,
        f.value:mapped_reporting_unit:reporting_unit_name::STRING       AS mapped_name
    FROM RAW.REPORTING_UNITS r,
         LATERAL FLATTEN(input => TRY_PARSE_JSON(r.mapped_reporting_units)) f
)
SELECT
    r.reporting_unit_code,
    r.reporting_unit_name,
    -- The upload screen turned the dot in "reporting_unit_type.reporting_unit_type_code"
    -- into an underscore, so the RAW column names repeat themselves. Renamed here.
    r.reporting_unit_type_reporting_unit_type_code  AS reporting_unit_type_code,
    r.reporting_unit_type_reporting_unit_type_name  AS reporting_unit_type_name,
    r.latitude,
    r.longitude,
    r.closed,
    r.private,
    MAX(IFF(m.map_type = 'H_LHN',         m.mapped_code, NULL)) AS lhn_code,
    MAX(IFF(m.map_type = 'H_LHN',         m.mapped_name, NULL)) AS lhn_name,
    MAX(IFF(m.map_type = 'STATE_MAPPING', m.mapped_code, NULL)) AS state_code
FROM RAW.REPORTING_UNITS r
LEFT JOIN mappings m
       ON m.reporting_unit_code = r.reporting_unit_code
GROUP BY 1, 2, 3, 4, 5, 6, 7, 8;


-- Quick look
SELECT COUNT(*) AS staging_ed_rows FROM STAGING.ED_WAITS;            -- expect 45,210 - 560 (peer group) = 44,650
SELECT * FROM STAGING.REPORTING_UNITS
WHERE reporting_unit_code IN ('H0600', 'H0602');                     -- Flinders, Noarlunga: LHN should be Southern Adelaide
