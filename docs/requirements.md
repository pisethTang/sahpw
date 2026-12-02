# Requirements

## Business question

How do SALHN's emergency departments perform on waiting times, compared with South Australia, and how has that changed over time?

## Users

| User | Need |
|---|---|
| SALHN executives | Headline performance and trend against SA |
| ED and operational managers | Year-on-year change; hospital comparison |
| Analysts | Detail table and reproducible, tested figures |

## Questions the dashboard answers

1. What % of SALHN ED visits started treatment on time in a given year?
2. Is that better or worse than the previous year?
3. How does SALHN compare with SA?
4. How has SALHN tracked against SA since 2011-12?
5. Where does each SA hospital rank?

## Scope

**In scope**
- ED waiting times (AIHW category `MYH-ED-WAITS`): visits (`MYH0011`) and % seen on time (`MYH0010`)
- All Australian public hospitals in the warehouse; SA focus in the dashboard
- Financial years 2011-12 to 2024-25
- Breakdown by triage category

**Out of scope**
- Patient-level data
- Other measures (length of stay, elective surgery, admissions)
- Private hospitals

## Data source

AIHW MyHospitals API (`https://myhospitalsapi.aihw.gov.au/api/v1`): flat data extract and reporting units endpoints. Updated annually.

## Non-functional requirements

| Area | Requirement |
|---|---|
| Accuracy | Totals reconcile to published AIHW figures; percentages weighted by visits |
| Privacy | Suppressed values never inferred or shown as zero |
| Reproducibility | Extract, SQL and dependencies (uv.lock) in version control |
| Security | No credentials in the repository |
| Refresh | Annual, after each AIHW release |

## Acceptance criteria

- All tests in `sql/04_tests.sql` return 0 failures
- Sum of SA hospital visits equals the published SA total
- Weighted hospital rates within 0.1 points of published SA and national rates
- Dashboard shows blank, not a misleading value, where data is suppressed
