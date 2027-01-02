Northfield NHS Foundation Trust — SYNTHETIC OPERATIONAL DATA

All records are fictional. Source reference data: /mnt/data/nhs_reference (seed 20261104). Operational seed 20261205.

Reporting admission start dates: 2024-01-01 to 2025-12-31. Admissions discharged after the reporting cutoff remain in this extract for complete episode reconciliation.

Three datasets: Admissions 155000, Bed_Stays 190000, Discharge_Readiness 125000. 35000 admissions have a transfer between beds; 125000 have a readiness record. No readiness record means status not documented, NOT no delay.

Beds are allocated with a chronological event scheduler. Admissions, bed stays, and discharge timestamps reconcile. Bed stay Movement_Reason indicates how that stay segment began.

Limitations: generated lengths of stay, case mix, readiness events, and hospital allocations are modelling assumptions, not calibrated NHS statistics. A transfer is within the same hospital and may be between beds in the same ward; not all transfers are ward transfers. All episodes are discharged; no open episodes are represented. Patients are reused without overlapping stays. No intentionally corrupted data in these clean source datasets.

SQL import: import after six reference tables; import Admissions, then Bed_Stays and Discharge_Readiness. Dates are ISO format, CSV UTF-8 BOM.

Validation metrics:
{
  "seed": 20261205,
  "counts": {
    "Admissions": 155000,
    "Bed_Stays": 190000,
    "Discharge_Readiness": 125000
  },
  "transfer_admissions": 35000,
  "checks_passed": 22,
  "admission_deferrals": 0,
  "mean_length_days": 2.47,
  "admissions_discharge_in_2026": 641,
  "admission_year_counts": {
    "2024": 75808,
    "2025": 79192
  }
}
