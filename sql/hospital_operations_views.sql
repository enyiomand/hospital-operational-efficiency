-- Hospital Operations Analytics | SQL Server
-- Synthetic NHS-style data. Select the project database in SSMS first.
-- Creates or updates the 11 Power BI views. The imported tables must exist.
-- GO separates SQL Server batches. View checks are in hospital_operations.sql, section 7.

-- 1. Dimensions

-- One row per hospital.
CREATE OR ALTER VIEW dbo.vw_Dim_Hospital
AS
SELECT
    Hospital_ID,
    Hospital_Name,
    Hospital_Type,
    Region,
    Opening_Date,
    Active_Status
FROM dbo.Hospitals;
GO

-- One row per department, with its hospital.
CREATE OR ALTER VIEW dbo.vw_Dim_Department
AS
SELECT
    d.Department_ID,
    d.Hospital_ID,
    h.Hospital_Name,
    d.Department_Name,
    d.Specialty,
    d.Active_Status
FROM dbo.Departments d
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID;
GO

-- One row per service unit, with its department and hospital.
CREATE OR ALTER VIEW dbo.vw_Dim_Service_Unit
AS
SELECT
    su.Unit_ID,
    su.Department_ID,
    d.Hospital_ID,
    h.Hospital_Name,
    d.Department_Name,
    su.Unit_Name,
    su.Unit_Type,
    su.Active_Status
FROM dbo.Service_Units su
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID;
GO

-- Daily calendar, 1 January 2024 to 31 January 2026. The extra month covers readiness dates.
CREATE OR ALTER VIEW dbo.vw_Dim_Date
AS
WITH Date_Numbers AS (
    SELECT TOP (762)
        ROW_NUMBER() OVER (
            ORDER BY (SELECT NULL)
        ) - 1 AS Day_Number
    FROM sys.all_objects
),
Calendar_Dates AS (
    SELECT
        DATEADD(
            DAY,
            Day_Number,
            CAST('2024-01-01' AS DATE)
        ) AS Full_Date
    FROM Date_Numbers
)
SELECT
    Full_Date AS Date,
    YEAR(Full_Date) AS Year,
    MONTH(Full_Date) AS Month_Number,
    DATENAME(MONTH, Full_Date) AS Month_Name,
    DATEPART(QUARTER, Full_Date) AS Quarter_Number,
    CONCAT(
        'Q',
        DATEPART(QUARTER, Full_Date)
    ) AS Quarter_Name,
    YEAR(Full_Date) * 100
        + MONTH(Full_Date) AS YearMonth_Key,
    CONVERT(
        CHAR(7),
        Full_Date,
        120
    ) AS YearMonth,
    DAY(Full_Date) AS Day_Of_Month,
    DATENAME(WEEKDAY, Full_Date) AS Day_Name
FROM Calendar_Dates;
GO

-- 2. Facts

-- One row per admission. Length of stay is in days.
CREATE OR ALTER VIEW dbo.vw_Fact_Admissions
AS
SELECT
    a.Admission_ID,
    a.Patient_ID,
    a.Initial_Unit_ID AS Unit_ID,
    d.Department_ID,
    d.Hospital_ID,
    CAST(a.Admission_DateTime AS DATE)
        AS Admission_Date,
    CAST(a.Discharge_DateTime AS DATE)
        AS Discharge_Date,
    a.Admission_DateTime,
    a.Discharge_DateTime,
    a.Admission_Type,
    a.Discharge_Destination,
    CASE
        WHEN a.Discharge_DateTime IS NOT NULL
             AND a.Discharge_DateTime >= a.Admission_DateTime
        THEN
            DATEDIFF(
                MINUTE,
                a.Admission_DateTime,
                a.Discharge_DateTime
            ) / 1440.0
        ELSE NULL
    END AS Length_Of_Stay_Days
FROM dbo.Admissions a
INNER JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID;
GO

-- One inpatient unit per day. Daily_Occupancy_Rate is a fraction.
CREATE OR ALTER VIEW dbo.vw_Fact_Bed_Occupancy
AS
SELECT
    bo.Occupancy_ID,
    bo.Unit_ID,
    su.Department_ID,
    d.Hospital_ID,
    CAST(bo.Report_Date AS DATE)
        AS Activity_Date,
    bo.Commissioned_Beds,
    bo.Closed_Beds,
    bo.Available_Beds,
    bo.Occupied_Beds,
    bo.Available_Beds - bo.Occupied_Beds
        AS Unoccupied_Beds,
    CASE
        WHEN bo.Available_Beds > 0
        THEN
            CAST(bo.Occupied_Beds AS DECIMAL(18,4))
            / bo.Available_Beds
        ELSE NULL
    END AS Daily_Occupancy_Rate
FROM dbo.Bed_Occupancy_Daily bo
INNER JOIN dbo.Service_Units su
    ON bo.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
WHERE su.Unit_Type = 'Inpatient';
GO

-- One outpatient unit per day. Unbooked slots are available minus booked.
CREATE OR ALTER VIEW dbo.vw_Fact_Outpatient_Activity
AS
SELECT
    dc.Capacity_ID,
    dc.Unit_ID,
    su.Department_ID,
    d.Hospital_ID,
    CAST(dc.Report_Date AS DATE) AS Activity_Date,
    dc.Available_Slots,
    dc.Booked_Slots,
    dc.Attended_Appointments,
    dc.DNA_Appointments,
    dc.Cancelled_Appointments,
    dc.Available_Slots - dc.Booked_Slots
        AS Unbooked_Slots
FROM dbo.Department_Capacity_Daily dc
INNER JOIN dbo.Service_Units su
    ON dc.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
WHERE su.Unit_Type = 'Outpatient';
GO

-- One row per cancellation. Appointment_Date is the scheduled date.
CREATE OR ALTER VIEW dbo.vw_Fact_Outpatient_Cancellations
AS
SELECT
    a.Appointment_ID,
    a.Slot_ID,
    a.Patient_ID,
    s.Unit_ID,
    su.Department_ID,
    d.Hospital_ID,
    CAST(s.Slot_Start AS DATE)
        AS Appointment_Date,
    CAST(a.Cancellation_DateTime AS DATE)
        AS Cancellation_Date,
    s.Slot_Start AS Appointment_Start,
    a.Cancellation_DateTime,
    a.Cancellation_Reason,
    a.Appointment_Status,
    CAST(
        DATEDIFF(
            MINUTE,
            a.Cancellation_DateTime,
            s.Slot_Start
        ) / 60.0
        AS DECIMAL(10,2)
    ) AS Cancellation_Notice_Hours,
    CASE
        WHEN a.Cancellation_DateTime IS NULL
            THEN 'Not Recorded'
        WHEN a.Cancellation_DateTime > s.Slot_Start
            THEN 'After Appointment Start'
        WHEN DATEDIFF(
            MINUTE,
            a.Cancellation_DateTime,
            s.Slot_Start
        ) < 1440
            THEN 'Under 24 Hours'
        WHEN DATEDIFF(
            MINUTE,
            a.Cancellation_DateTime,
            s.Slot_Start
        ) < 2880
            THEN '24–Under 48 Hours'
        ELSE '48 Hours or More'
    END AS Cancellation_Notice_Band
FROM dbo.Appointments a
INNER JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
INNER JOIN dbo.Service_Units su
    ON s.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
WHERE a.Appointment_Status = 'Cancelled';
GO

-- One row per shift, attributed to the unit worked rather than the home unit.
CREATE OR ALTER VIEW dbo.vw_Fact_Staffing
AS
SELECT
    ss.Shift_ID,
    ss.Staff_ID,
    ss.Unit_ID,
    su.Department_ID,
    d.Hospital_ID,
    CAST(ss.Shift_Start AS DATE) AS Activity_Date,
    ss.Shift_Start,
    ss.Shift_End,
    s.Staff_Role,
    s.Staff_Grade,
    s.Employment_Type,
    ss.Shift_Type,
    ss.Paid_Hours,
    ss.Applied_Hourly_Rate,
    ss.Shift_Cost,
    CASE
        WHEN ss.Shift_Type IN (
            'Agency',
            'Bank',
            'Overtime'
        )
        THEN 'Non-Regular'
        ELSE 'Regular'
    END AS Staffing_Category
FROM dbo.Staff_Shifts ss
INNER JOIN dbo.Staff s
    ON ss.Staff_ID = s.Staff_ID
INNER JOIN dbo.Service_Units su
    ON ss.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID;
GO

-- One department, month and cost category. No unit-level allocation.
CREATE OR ALTER VIEW dbo.vw_Fact_Operational_Costs
AS
SELECT
    oc.Cost_ID,
    oc.Department_ID,
    d.Hospital_ID,
    CAST(oc.Cost_Month AS DATE) AS Cost_Date,
    oc.Cost_Category,
    oc.Cost_Behaviour,
    oc.Amount_GBP
FROM dbo.Operational_Costs oc
INNER JOIN dbo.Departments d
    ON oc.Department_ID = d.Department_ID;
GO

-- One row per readiness record. Group by readiness date, not admission date.
CREATE OR ALTER VIEW dbo.vw_Fact_Discharge_Readiness
AS
SELECT
    dr.Readiness_ID,
    dr.Admission_ID,
    a.Patient_ID,
    a.Initial_Unit_ID AS Unit_ID,
    su.Department_ID,
    d.Hospital_ID,
    CAST(dr.Ready_DateTime AS DATE)
        AS Readiness_Date,
    dr.Ready_DateTime,
    dr.Delay_Reason,
    dr.Delay_Hours,
    a.Admission_Type,
    CASE
        WHEN dr.Delay_Hours = 0
            THEN 'No Delay'
        WHEN dr.Delay_Hours < 1
            THEN 'Under 1 Hour'
        WHEN dr.Delay_Hours < 4
            THEN '1–Under 4 Hours'
        WHEN dr.Delay_Hours < 12
            THEN '4–Under 12 Hours'
        WHEN dr.Delay_Hours < 24
            THEN '12–Under 24 Hours'
        ELSE '24 Hours or More'
    END AS Delay_Band
FROM dbo.Discharge_Readiness dr
INNER JOIN dbo.Admissions a
    ON dr.Admission_ID = a.Admission_ID
INNER JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID;
GO
