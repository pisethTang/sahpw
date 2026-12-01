-- =====================================================================
-- 04_tests.sql : data quality tests
-- Every query should return the value in its comment, or ZERO rows.
-- Run all: Ctrl+A, then Run (results appear in the history list), or one at a time.
-- =====================================================================

USE DATABASE SAHPW;

-- T1 Completeness: RAW matches the extract
SELECT COUNT(*) AS raw_rows FROM RAW.ED_WAITS;                                -- expect 45,210

-- T2 Grain is unique in the fact table (Snowflake does not enforce keys)
SELECT reporting_unit_code, period_key, triage_code, COUNT(*) AS n
FROM MART.FACT_ED_WAIT
GROUP BY 1, 2, 3
HAVING COUNT(*) > 1;                                                         -- expect 0 rows

-- T3 Each dimension key appears once
SELECT reporting_unit_code FROM MART.DIM_REPORTING_UNIT GROUP BY 1 HAVING COUNT(*) > 1;   -- 0 rows
SELECT period_key          FROM MART.DIM_PERIOD         GROUP BY 1 HAVING COUNT(*) > 1;   -- 0 rows
SELECT triage_code         FROM MART.DIM_TRIAGE         GROUP BY 1 HAVING COUNT(*) > 1;   -- 0 rows

-- T4 No orphans: every fact row joins to every dimension
SELECT COUNT(*) AS orphans
FROM MART.FACT_ED_WAIT f
LEFT JOIN MART.DIM_REPORTING_UNIT u ON u.reporting_unit_code = f.reporting_unit_code
LEFT JOIN MART.DIM_PERIOD         p ON p.period_key          = f.period_key
LEFT JOIN MART.DIM_TRIAGE         t ON t.triage_code         = f.triage_code
WHERE u.reporting_unit_code IS NULL OR p.period_key IS NULL OR t.triage_code IS NULL;  -- expect 0

-- T5 Valid ranges
SELECT COUNT(*) AS bad_pct  FROM MART.FACT_ED_WAIT WHERE pct_seen_on_time NOT BETWEEN 0 AND 100;  -- 0
SELECT COUNT(*) AS bad_count FROM MART.FACT_ED_WAIT WHERE presentations < 0;                       -- 0

-- T6 Suppressed values were never turned into numbers
SELECT COUNT(*) AS leaked FROM STAGING.ED_WAITS WHERE is_suppressed AND value IS NOT NULL;        -- 0

-- T7 Reconciliation: total SA presentations, hospitals vs published state figure, latest year
SELECT
    SUM(IFF(u.unit_type = 'Hospital', f.presentations, 0)) AS sum_of_sa_hospitals,
    SUM(IFF(u.unit_type = 'State',    f.presentations, 0)) AS published_sa_total
FROM MART.FACT_ED_WAIT f
JOIN MART.DIM_REPORTING_UNIT u ON u.reporting_unit_code = f.reporting_unit_code
JOIN MART.DIM_TRIAGE t         ON t.triage_code = f.triage_code
WHERE u.state_code = 'SA'
  AND f.period_key = (SELECT MAX(period_key) FROM MART.DIM_PERIOD)
  AND t.triage_order BETWEEN 1 AND 5;            -- close but not always equal: small EDs may be excluded or suppressed


-- =====================================================================
-- TEST SUMMARY: all tests in one table. Every row should show 0 failures.
-- =====================================================================
SELECT 'T2 duplicate fact rows' AS test, COUNT(*) AS failures FROM (
    SELECT 1 FROM MART.FACT_ED_WAIT GROUP BY reporting_unit_code, period_key, triage_code HAVING COUNT(*) > 1)
UNION ALL SELECT 'T3 duplicate units', COUNT(*) FROM (
    SELECT 1 FROM MART.DIM_REPORTING_UNIT GROUP BY reporting_unit_code HAVING COUNT(*) > 1)
UNION ALL SELECT 'T3 duplicate periods', COUNT(*) FROM (
    SELECT 1 FROM MART.DIM_PERIOD GROUP BY period_key HAVING COUNT(*) > 1)
UNION ALL SELECT 'T4 orphan fact rows', COUNT(*)
    FROM MART.FACT_ED_WAIT f
    LEFT JOIN MART.DIM_REPORTING_UNIT u ON u.reporting_unit_code = f.reporting_unit_code
    LEFT JOIN MART.DIM_PERIOD p ON p.period_key = f.period_key
    LEFT JOIN MART.DIM_TRIAGE t ON t.triage_code = f.triage_code
    WHERE u.reporting_unit_code IS NULL OR p.period_key IS NULL OR t.triage_code IS NULL
UNION ALL SELECT 'T5 pct out of range', COUNT(*) FROM MART.FACT_ED_WAIT WHERE pct_seen_on_time NOT BETWEEN 0 AND 100
UNION ALL SELECT 'T6 suppressed values leaked', COUNT(*) FROM STAGING.ED_WAITS WHERE is_suppressed AND value IS NOT NULL;
-- Result on 1 Dec 2026: all 0. T7 reconciliation: 577,514 = 577,514 (SA, 2024-25).
