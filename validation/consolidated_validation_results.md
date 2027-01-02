# Hospital operations: consolidated validation results

This is a record of the completed synthetic hospital project. It combines the three original generation reports, the SQL Server results recorded during the project and selected checks already reproduced from the source CSVs. It is not a new execution of the cleaned SQL.

## Generation checks

The [original results by stage](generation_checks.csv) preserve the reported status and detail of each check. These checks covered the rules listed in the source reports, not every later business rule.

| Stage | Checks marked PASS | Source rows |
| --- | ---: | ---: |
| Reference tables | 24 | 104,281 |
| Inpatient activity | 22 | 470,000 |
| Remaining operational tables | 30 | 1,746,410 |
| **Total** | **76** | **2,320,691** |

## SQL Server and reporting results

| Check | Recorded result |
| --- | --- |
| Database structure | 15 tables, 94 columns, 15 primary keys, 3 unique constraints and 17 enabled, trusted foreign keys. |
| Admissions and stays | 155,000 admissions, 190,000 bed stays. No stays outside their admission periods. The 35,000 admissions with two stays represent transfers, not duplicate records. |
| Inpatient occupancy | 16,082 unit-days. 387,944 occupied of 877,200 available bed-days (44.23%). No over-capacity or capacity arithmetic errors. |
| Outpatient reconciliation | 450,000 slots = 360,000 booked + 90,000 unbooked. The booked slots reconcile to 284,282 attended, 32,115 DNA and 43,603 cancelled. All six aggregate differences were zero. |
| Outpatient daily counts | All 17,544 unit-days reconciled to detail, including 219 days with zero slots. |
| Workforce | 900,000 shifts, 8,363,407.50 paid hours and £228,609,496.99 staffing cost. |
| Operating costs | 2,784 non-pay records totalling £71,380,296.31. No duplicate department, month and category combinations. |
| Discharge readiness | 125,000 records, including 19,632 with a recorded delay of at least four hours. The other 30,000 admissions have no readiness record and are not in this rate's denominator. |
| Reporting calendar | 762 dates through 31 January 2026. All readiness dates matched, including 497 records in January 2026. |

## Exceptions and interpretation

- **Patient registration:** 1,252 registration years precede the recorded birth year. The original generation check covered birth-year bounds, not this comparison. Do not use these records to estimate time since registration without handling the inconsistency.
- **Shift overlap:** 2,335 consecutive shift pairs for the same staff member overlapped by 60 minutes in the same unit. These are pairs, not unique staff members. Recorded hours are not a measure of unique time on duty.
- **Delay reasons:** 105,379 records had no reason. Of these, 105,368 were under four recorded hours. The remaining 11 were stored as 4.00 hours but the timestamps show less than four hours. The generator assigned reasons before rounding. The dashboard uses recorded hours.

The exceptions are present in the source data. They were documented rather than corrected, so the published figures remain comparable with the report.

## SQL references

- [Validation and reconciliation](../sql/hospital_operations.sql) — sections 1–7 contain the checks. Section 8 documents the constraint statements without executing them.
- [Operational analysis](../sql/hospital_operations_analysis.sql) — business measures by service area.
- [Reporting views](../sql/hospital_operations_views.sql) — final definitions for the four dimensions and seven facts.
