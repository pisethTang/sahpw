-- =====================================================================
-- 03_mart.sql : STAGING -> MART (star schema for Power BI)
--
--                 DIM_PERIOD
--                     |
--   DIM_REPORTING_UNIT -- FACT_ED_WAIT -- DIM_TRIAGE
--
-- Keys: natural business keys (reporting_unit_code, period_key, triage_code).
-- Run all: Ctrl+A, then Run.
-- =====================================================================

USE DATABASE SAHPW;

-- ---------------------------------------------------------------------
-- FACT_ED_WAIT
-- Grain: one row per reporting unit x financial year x triage category.
-- The two source measures are pivoted into columns so Power BI can
-- calculate a WEIGHTED % seen on time:
--     SUM(seen_on_time_est) / SUM(presentations)
-- BR4  Never average percentages across hospitals: weight by presentations.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE MART.FACT_ED_WAIT AS
WITH pivoted AS (
    SELECT
        reporting_unit_code,
        YEAR(period_end)                                                  AS period_key,
        triage_code,
        MAX(IFF(measure_code = 'MYH0011', value, NULL))                   AS presentations,
        MAX(IFF(measure_code = 'MYH0010', value, NULL))                   AS pct_seen_on_time,
        BOOLOR_AGG(IFF(measure_code = 'MYH0011', is_suppressed, FALSE))   AS presentations_suppressed,
        BOOLOR_AGG(IFF(measure_code = 'MYH0010', is_suppressed, FALSE))   AS pct_suppressed
    FROM STAGING.ED_WAITS
    WHERE measure_code IN ('MYH0010', 'MYH0011')
    GROUP BY 1, 2, 3
)
SELECT
    *,
    ROUND(presentations * pct_seen_on_time / 100)                          AS seen_on_time_est
FROM pivoted;


-- ---------------------------------------------------------------------
-- DIM_REPORTING_UNIT
-- One row per hospital / LHN / state / national unit.
-- If a unit's name changed over the years, the most recent name is kept,
-- so each code appears exactly once (required for a one-to-many relationship).
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE MART.DIM_REPORTING_UNIT AS
WITH units AS (
    SELECT reporting_unit_code, reporting_unit_name, reporting_unit_type_code, state_code
    FROM STAGING.ED_WAITS
    QUALIFY ROW_NUMBER() OVER (PARTITION BY reporting_unit_code ORDER BY period_end DESC) = 1
)
SELECT
    u.reporting_unit_code,
    u.reporting_unit_name,
    u.reporting_unit_type_code,
    CASE u.reporting_unit_type_code
        WHEN 'H'   THEN 'Hospital'
        WHEN 'LHN' THEN 'Local Hospital Network'
        WHEN 'S'   THEN 'State'
        WHEN 'NAT' THEN 'National'
    END                                                     AS unit_type,
    COALESCE(u.state_code, ru.state_code)                   AS state_code,
    -- BR5 The source mapping runs both ways: an LHN row "maps" to one of its
    -- hospitals. Only hospitals take their LHN from the mapping; an LHN is its own LHN.
    CASE u.reporting_unit_type_code
        WHEN 'H'   THEN ru.lhn_code
        WHEN 'LHN' THEN u.reporting_unit_code
    END                                                     AS lhn_code,
    CASE u.reporting_unit_type_code
        WHEN 'H'   THEN ru.lhn_name
        WHEN 'LHN' THEN u.reporting_unit_name
    END                                                     AS lhn_name,
    ru.latitude,
    ru.longitude,
    (COALESCE(ru.lhn_name, '') ILIKE '%Southern Adelaide%'
     OR u.reporting_unit_name ILIKE '%Southern Adelaide%')  AS is_salhn
FROM units u
LEFT JOIN STAGING.REPORTING_UNITS ru
       ON ru.reporting_unit_code = u.reporting_unit_code;


-- ---------------------------------------------------------------------
-- DIM_PERIOD
-- Australian financial year, e.g. period_key 2019 = "2018-19"
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE MART.DIM_PERIOD AS
SELECT DISTINCT
    YEAR(period_end)                                              AS period_key,
    period_start,
    period_end,
    YEAR(period_start) || '-' || RIGHT(YEAR(period_end)::STRING, 2) AS financial_year
FROM STAGING.ED_WAITS;


-- ---------------------------------------------------------------------
-- DIM_TRIAGE
-- Australasian Triage Scale: category 1 (most urgent) to 5,
-- with the recommended maximum wait before treatment starts.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE MART.DIM_TRIAGE AS
WITH t AS (
    SELECT triage_code, triage_name
    FROM STAGING.ED_WAITS
    QUALIFY ROW_NUMBER() OVER (PARTITION BY triage_code ORDER BY period_end DESC) = 1
)
SELECT
    triage_code,
    triage_name,
    CASE
        WHEN triage_name ILIKE 'resus%'      THEN 1
        WHEN triage_name ILIKE 'emergency%'  THEN 2
        WHEN triage_name ILIKE 'urgent%'     THEN 3
        WHEN triage_name ILIKE 'semi%'       THEN 4
        WHEN triage_name ILIKE 'non%'        THEN 5
        ELSE 9                                              -- e.g. 'All' / totals
    END AS triage_order,
    CASE
        WHEN triage_name ILIKE 'resus%'      THEN 0         -- immediately
        WHEN triage_name ILIKE 'emergency%'  THEN 10
        WHEN triage_name ILIKE 'urgent%'     THEN 30
        WHEN triage_name ILIKE 'semi%'       THEN 60
        WHEN triage_name ILIKE 'non%'        THEN 120
    END AS target_minutes
FROM t;


-- Quick look
SELECT * FROM MART.DIM_TRIAGE ORDER BY triage_order;
SELECT * FROM MART.DIM_REPORTING_UNIT WHERE is_salhn;
