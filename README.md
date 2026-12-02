# ED Waiting Times Data Warehouse and SALHN Dashboard

A national data warehouse of Australian emergency department (ED) waiting times, with a Power BI dashboard comparing the Southern Adelaide Local Health Network (SALHN) against South Australia.

![Dashboard](docs/images/dashboard.png)

**Stack:** Python (uv) · Snowflake · SQL · Power BI · DAX
**Data:** AIHW MyHospitals API, 45,210 records, 2011-12 to 2024-25

---

## The question

> How do SALHN's emergency departments (Flinders Medical Centre, Noarlunga Hospital) perform on waiting times, compared with South Australia as a whole, and how has that changed over time?

The measure is **% seen on time**: the share of ED visits where treatment started within the recommended time for the patient's triage category (Resuscitation: immediately; Emergency: 10 min; Urgent: 30 min; Semi-urgent: 60 min; Non-urgent: 120 min).

Full requirements: [docs/requirements.md](docs/requirements.md)

## Architecture

```
AIHW MyHospitals API
   → Python extract (extract/extract_my_hospital.py)      45,210 rows, JSON → CSV
   → Snowflake RAW       data exactly as received
   → Snowflake STAGING   cleaned, typed, business rules applied
   → Snowflake MART      star schema: 1 fact table, 3 dimensions
   → Power BI            Import mode, 8 DAX measures, 1-page dashboard
```

**Why Import mode in Power BI:** the data is small (45,000 rows) and updated once a year, so Import is faster for users and uses no Snowflake compute after refresh. DirectQuery would add latency and warehouse cost with no benefit.

## Lifecycle followed

| Step | Output |
|---|---|
| 1. Requirements | [docs/requirements.md](docs/requirements.md) |
| 2. Source analysis | Profiling queries on RAW: measures, reporting-unit levels, years covered, suppression codes |
| 3. Design | Star schema + [source-to-target mapping](docs/source_to_target_mapping.md) |
| 4. Build | Python extract, SQL layers (`sql/01` to `03`), Power BI model and measures |
| 5. Test | `sql/04_tests.sql` + reconciliation against published AIHW figures |
| 6. Document | This README and `docs/` |

## Warehouse design

| Table | Grain (one row per…) | Rows |
|---|---|---|
| `MART.FACT_ED_WAIT` | reporting unit × financial year × triage category | visits, % seen on time, estimated visits seen on time |
| `MART.DIM_REPORTING_UNIT` | hospital, Local Hospital Network, state or nation | name, type, LHN, state, coordinates, SALHN flag |
| `MART.DIM_PERIOD` | financial year | key, start and end dates, label (e.g. 2024-25) |
| `MART.DIM_TRIAGE` | triage category | name, order, recommended maximum wait |

The two source measures (`MYH0011` visits, `MYH0010` % seen on time) are pivoted into columns in the fact table, so Power BI can calculate a **weighted** percentage for any group of hospitals.

## Business rules

| # | Rule | Where |
|---|---|---|
| BR1 | Keep Hospital, LHN, State and National rows; exclude Peer Group rows | STAGING |
| BR2 | A suppressed value is **unknown, not zero**: set to NULL and flagged | STAGING |
| BR3 | Drop source columns that are always empty | STAGING |
| BR4 | Never average percentages across units: weight by visits | MART, DAX |
| BR5 | Source hospital-to-LHN mapping runs both ways; only hospitals take their LHN from it | MART |
| BR6 | Show % seen on time only when at least 80% of visits have a published figure (coverage rule) | DAX |
| BR7 | Comparisons (change vs previous year, gap vs SA) are blank when either side is missing | DAX |

Details and rationale: [docs/source_to_target_mapping.md](docs/source_to_target_mapping.md)

## Data quality and reconciliation

| Test | Result |
|---|---|
| T1 RAW row count matches extract | 45,210 = 45,210 ✅ |
| STAGING keeps expected rows (RAW minus 560 Peer Group rows) | 44,650 ✅ |
| T2 Fact grain is unique | 0 duplicates ✅ |
| T3 Each dimension key appears once | 0 duplicates ✅ |
| T4 No orphan fact rows | 0 ✅ |
| T5 Percentages within 0–100 | 0 failures ✅ |
| T6 Suppressed values never become numbers | 0 leaks ✅ |
| T7 Sum of SA hospitals = published SA total visits (2024-25) | 577,514 = 577,514 ✅ |
| T8 Weighted hospital rate vs published national rate (2023-24) | 66.97% vs 67.05% (0.08 points) ✅ |
| T9 Weighted SA hospital rate vs published SA rate (2018-19) | 58.18% vs 58.17% (0.01 points) ✅ |

T8 and T9 differ slightly because AIHW publishes hospital percentages as whole numbers, and some small hospitals' figures are suppressed.

## DAX measures

| Measure | Purpose |
|---|---|
| `Total Presentations` | Total ED visits |
| `Presentations With %` | Visits whose % seen on time was published (denominator for BR4) |
| `Coverage %` | Share of visits with a published figure (BR6) |
| `% Seen On Time` | Weighted % seen on time, blank below 80% coverage |
| `% Seen On Time PY` | Same, previous financial year |
| `Change vs PY` | Change in percentage points (BR7) |
| `SA % Seen On Time` | Published SA figure, for any row |
| `Gap vs SA` | Difference from SA in percentage points (BR7) |

## What the data shows

- In **2024-25**, SALHN saw **43.5%** of ED visits on time, **9.9 points below** the SA figure, but **15.5 points higher** than in 2023-24.
- SALHN tracked close to SA until 2019-20, then fell to about **25% in 2022-23**. At Flinders Medical Centre that year, 14% of Urgent visits started treatment within 30 minutes.
- In **2013-14 and 2014-15**, AIHW suppressed most SA categories; without the coverage rule (BR6), the SA rate would wrongly show 100%.

## Privacy and governance

- Uses **aggregate, public** data only. No patient-level records.
- AIHW suppresses small counts to protect privacy; this project keeps them as unknown and never infers them (BR2).
- With patient-level data, the same design would add: de-identification before loading, role-based access in Snowflake, row-level security in Power BI, and synthetic data for development and testing, in line with SA Health's synthetic data initiative.
- Credentials are kept out of the repository (`.env`, `.gitignore`).

## How to run

```bash
# 1. Extract
uv sync
uv run python extract/extract_my_hospital.py      # writes data/raw/*.csv

# 2. Load: upload both CSVs to SAHPW.RAW in Snowsight (Load data into a Table)

# 3. Transform and test: run in Snowflake, in order
sql/01_raw.sql  sql/02_staging.sql  sql/03_mart.sql  sql/04_tests.sql

# 4. Report: open powerbi/dashboard.pbix, update the Snowflake server, Refresh
```

## Limitations

- Source percentages are whole numbers, so weighted rates carry small rounding error.
- Loading to RAW is manual; refresh in Power BI is manual.

## Next steps

- Automate the load: Azure Blob Storage + Azure Data Factory, with a Snowflake stored procedure to rebuild STAGING and MART
- Scheduled refresh and alerting on failed tests
- Evaluate Microsoft Fabric as a combined platform

## Repository

```
├── extract/extract_my_hospital.py
├── sql/01_raw.sql … 04_tests.sql
├── powerbi/dashboard.pbix
├── docs/requirements.md
├── docs/source_to_target_mapping.md
├── docs/images/
├── pyproject.toml, uv.lock
```

**Data source:** Australian Institute of Health and Welfare, MyHospitals.
