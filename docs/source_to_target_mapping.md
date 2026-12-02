# Source-to-target mapping

Source: AIHW MyHospitals API, loaded unchanged into `SAHPW.RAW`.
- `RAW.ED_WAITS`: flat data extract for `MYH-ED-WAITS` (45,210 rows, 61 columns)
- `RAW.REPORTING_UNITS`: hospitals, networks, states (1,430 rows)

## STAGING.ED_WAITS (from RAW.ED_WAITS)

| Target column | Source column | Transformation | Rule |
|---|---|---|---|
| reporting_unit_code | reporting_unit_code | As is | |
| reporting_unit_name | reporting_unit_name | As is | |
| reporting_unit_type_code | reporting_unit_type_code | Filter: keep `H`, `LHN`, `S`, `NAT` | BR1 |
| state_code | mapped_state | Rename | |
| measure_code | measure_code | As is (`MYH0010`, `MYH0011`) | |
| measure_name, units_name | measure_name, units_name | As is | |
| triage_code | reported_measure_category_code | NULL → `ALL` | |
| triage_name | reported_measure_category_name | NULL → `All` | |
| period_start, period_end | reporting_start_date, reporting_end_date | Cast to DATE | |
| suppression_code | suppression | As is | |
| is_suppressed | suppression | `suppression IS NOT NULL` | BR2 |
| value | value | Cast to number; NULL when suppressed | BR2 |
| caveat_footnotes | caveat_footnotes | As is | |
| *(about 40 columns)* | caveat, meta tags, peer, proxy, etc. | Dropped: always empty | BR3 |

## STAGING.REPORTING_UNITS (from RAW.REPORTING_UNITS)

| Target column | Source column | Transformation |
|---|---|---|
| reporting_unit_code, reporting_unit_name | same | As is |
| reporting_unit_type_code, reporting_unit_type_name | reporting_unit_type_reporting_unit_type_code / _name | Rename (upload replaced `.` with `_`) |
| latitude, longitude, closed, private | same | As is |
| lhn_code, lhn_name | mapped_reporting_units (JSON) | `PARSE_JSON` + `FLATTEN`, keep map type `H_LHN` |
| state_code | mapped_reporting_units (JSON) | Same, keep map type `STATE_MAPPING` |

## MART

| Target | Source | Transformation | Rule |
|---|---|---|---|
| FACT_ED_WAIT.period_key | STAGING period_end | `YEAR(period_end)`; 2025 = 2024-25 | |
| FACT_ED_WAIT.presentations | value where measure `MYH0011` | Pivot to column | BR4 |
| FACT_ED_WAIT.pct_seen_on_time | value where measure `MYH0010` | Pivot to column | BR4 |
| FACT_ED_WAIT.presentations_suppressed, pct_suppressed | is_suppressed | Pivot to columns | BR2 |
| FACT_ED_WAIT.seen_on_time_est | presentations × pct / 100 | Rounded | BR4 |
| DIM_REPORTING_UNIT.* | STAGING tables | One row per code, latest name | |
| DIM_REPORTING_UNIT.lhn_code, lhn_name | STAGING.REPORTING_UNITS | Hospitals: from mapping; LHN: itself | BR5 |
| DIM_REPORTING_UNIT.is_salhn | lhn_name, unit name | Contains "Southern Adelaide" | |
| DIM_PERIOD.financial_year | period dates | e.g. `2024-25` | |
| DIM_TRIAGE.triage_order, target_minutes | triage_name | Australasian Triage Scale: 1–5; 0, 10, 30, 60, 120 min | |

## Business rules

| # | Rule | Rationale |
|---|---|---|
| BR1 | Keep Hospital, LHN, State, National; exclude Peer Group | Peer groups overlap other levels and aren't used |
| BR2 | Suppressed value = unknown, not zero | Treating it as 0 understates performance; values are hidden for privacy |
| BR3 | Drop always-empty columns | Simpler model, no information lost |
| BR4 | Weight percentages by visits | A simple average treats a 900-visit hospital like a 90,000-visit hospital |
| BR5 | Only hospitals take their LHN from the mapping | The source mapping also links each LHN *down* to a hospital, which mislabelled the LHN |
| BR6 | Show % seen on time only at ≥ 80% coverage | In 2013-14 and 2014-15 only Resuscitation (1.3% of SA visits) was published, which made SA show 100%. The 80% threshold is an assumption. |
| BR7 | Comparisons blank when either side is missing | Prevents "blank − 58%" being shown as −58 points |

## Source notes

| Note | Handling |
|---|---|
| Rows mix 5 levels (hospital, LHN, state, national, peer group) | Always filter to one level; dashboard locked to hospitals |
| Suppression codes: `<5`, `NP`, `NP†`, `*`, `-`, `Not peered` (about 5% of rows) | BR2 |
| 146 rows have visits but no % (code `-`) | BR2, excluded from the % denominator |
| Percentages published as whole numbers (`decimal_places` = 0) | Small rounding error in weighted rates; documented |
| State codes are mixed case (`SA`, `NSW`, `Qld`, `Vic`, `Tas`) | Filters must match exactly |
| Some hospitals start reporting later (e.g. Mount Barker 2019-20) | Blank, not zero, in earlier years |
| API blocks the default Python user agent (HTTP 403) | Extract sends a browser-style User-Agent |
