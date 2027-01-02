-- Hospital Operations Analytics | SQL Server
-- Synthetic NHS-style data. Select the project database in SSMS first.
-- Read-only validation and reconciliation. Sections 1–6 use the imported tables.
-- Section 7 checks existing reporting views. Section 8 is documentation only.

-- 1. Reference tables and key checks

-- Hospital, department and unit counts.
SELECT 'Hospitals' AS Table_Name, COUNT(*) AS Total_Records
FROM dbo.Hospitals
UNION ALL
SELECT 'Departments', COUNT(*)
FROM dbo.Departments
UNION ALL
SELECT 'Service_Units', COUNT(*)
FROM dbo.Service_Units;

-- Unit mix by service type.
SELECT
    Unit_Type,
    COUNT(*) AS Total_Units
FROM dbo.Service_Units
GROUP BY Unit_Type
ORDER BY Total_Units DESC;

-- Patient count and distinct identifiers.
SELECT
    COUNT(*) AS Total_Patients,
    COUNT(DISTINCT Patient_ID) AS Unique_Patients
FROM dbo.Patients;

-- Required patient fields.
SELECT
    SUM(CASE WHEN Patient_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Patient_ID,
    SUM(CASE WHEN Birth_Year IS NULL THEN 1 ELSE 0 END)
        AS Missing_Birth_Year,
    SUM(CASE WHEN Sex IS NULL OR LTRIM(RTRIM(Sex)) = ''
        THEN 1 ELSE 0 END) AS Missing_Sex,
    SUM(CASE WHEN Registration_Date IS NULL THEN 1 ELSE 0 END)
        AS Missing_Registration_Date
FROM dbo.Patients;

-- Duplicate patient identifiers.
SELECT
    Patient_ID,
    COUNT(*) AS Number_of_Records
FROM dbo.Patients
GROUP BY Patient_ID
HAVING COUNT(*) > 1;

-- Birth year and registration checks. Registration before birth year is a source-data issue.
SELECT
    Patient_ID,
    Birth_Year,
    Registration_Date
FROM dbo.Patients
WHERE
    Birth_Year < 1900
    OR Birth_Year > 2025
    OR Birth_Year > YEAR(Registration_Date)
    OR Registration_Date IS NULL;

-- Staff count and distinct identifiers.
SELECT
    COUNT(*) AS Total_Staff,
    COUNT(DISTINCT Staff_ID) AS Unique_Staff
FROM dbo.Staff;

-- Required staff fields. End_Date can be NULL for ongoing employment.
SELECT *
FROM dbo.Staff
WHERE
    Staff_ID IS NULL
    OR Home_Unit_ID IS NULL
    OR Staff_Role IS NULL
    OR Staff_Grade IS NULL
    OR Employment_Type IS NULL
    OR Hire_Date IS NULL
    OR Base_Hourly_Rate IS NULL;

-- Employment dates and base hourly rates.
SELECT *
FROM dbo.Staff
WHERE
    End_Date < Hire_Date
    OR Base_Hourly_Rate <= 0;

-- Bed inventory and inpatient unit coverage.
SELECT
    COUNT(*) AS Total_Beds,
    COUNT(DISTINCT Bed_ID) AS Unique_Beds,
    COUNT(DISTINCT Unit_ID) AS Units_With_Beds
FROM dbo.Beds;

-- Only inpatient units should have beds.
SELECT
    b.Bed_ID,
    b.Unit_ID,
    s.Unit_Type
FROM dbo.Beds b
LEFT JOIN dbo.Service_Units s
    ON b.Unit_ID = s.Unit_ID
WHERE s.Unit_ID IS NULL
   OR s.Unit_Type <> 'Inpatient';

-- Check commissioning dates; a NULL decommissioning date is valid.
SELECT
    Bed_ID,
    Commissioned_Date,
    Decommissioned_Date
FROM dbo.Beds
WHERE Commissioned_Date IS NULL
   OR (
       Decommissioned_Date IS NOT NULL
       AND Decommissioned_Date < Commissioned_Date
   );

-- Primary key audit.
SELECT
    t.name AS Table_Name,
    CASE
        WHEN pk.name IS NOT NULL THEN 'Yes'
        ELSE 'No'
    END AS Has_Primary_Key,
    pk.name AS Primary_Key_Name
FROM sys.tables t
LEFT JOIN sys.key_constraints pk
    ON t.object_id = pk.parent_object_id
   AND pk.type = 'PK'
WHERE t.schema_id = SCHEMA_ID('dbo')
ORDER BY t.name;

-- Foreign key audit. Both flags should be zero for all 17 relationships.
SELECT
    OBJECT_NAME(fk.parent_object_id) AS Source_Table,
    fk.name AS Foreign_Key_Name,
    OBJECT_NAME(fk.referenced_object_id) AS Referenced_Table,
    fk.is_disabled AS Is_Disabled,
    fk.is_not_trusted AS Is_Not_Trusted
FROM sys.foreign_keys fk
WHERE OBJECT_SCHEMA_NAME(fk.parent_object_id) = 'dbo'
ORDER BY Source_Table, Foreign_Key_Name;

-- Data types for the inpatient and organisational keys.
SELECT
    TABLE_NAME,
    COLUMN_NAME,
    DATA_TYPE,
    NUMERIC_PRECISION,
    NUMERIC_SCALE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'dbo'
  AND (
       (TABLE_NAME = 'Departments'
        AND COLUMN_NAME = 'Hospital_ID')
    OR (TABLE_NAME = 'Hospitals'
        AND COLUMN_NAME = 'Hospital_ID')
    OR (TABLE_NAME = 'Admissions'
        AND COLUMN_NAME IN ('Admission_ID', 'Initial_Unit_ID'))
    OR (TABLE_NAME = 'Service_Units'
        AND COLUMN_NAME = 'Unit_ID')
    OR (TABLE_NAME = 'Bed_Stays'
        AND COLUMN_NAME IN ('Admission_ID', 'Bed_ID'))
    OR (TABLE_NAME = 'Beds'
        AND COLUMN_NAME = 'Bed_ID')
    OR (TABLE_NAME = 'Discharge_Readiness'
        AND COLUMN_NAME = 'Admission_ID')
  )
ORDER BY TABLE_NAME, COLUMN_NAME;

-- Check the three unique constraints, including the order of each composite key.
SELECT OBJECT_NAME(k.parent_object_id) AS Table_Name,
       k.name AS Constraint_Name, i.key_ordinal, c.name AS Column_Name
FROM sys.key_constraints k
JOIN sys.index_columns i
    ON k.parent_object_id = i.object_id AND k.unique_index_id = i.index_id
JOIN sys.columns c
    ON c.object_id = i.object_id AND c.column_id = i.column_id
WHERE k.type = 'U' AND OBJECT_SCHEMA_NAME(k.parent_object_id) = 'dbo'
  AND i.key_ordinal > 0
ORDER BY Table_Name, Constraint_Name, i.key_ordinal;

-- 2. Referential integrity. The following queries flag unmatched rows or count them.

-- Five organisational and inpatient relationships.
SELECT
    'Departments -> Hospitals' AS Relationship,
    COUNT(*) AS Invalid_References
FROM dbo.Departments d
LEFT JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
WHERE h.Hospital_ID IS NULL
UNION ALL
SELECT
    'Admissions -> Service_Units',
    COUNT(*)
FROM dbo.Admissions a
LEFT JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
WHERE su.Unit_ID IS NULL
UNION ALL
SELECT
    'Bed_Stays -> Admissions',
    COUNT(*)
FROM dbo.Bed_Stays bs
LEFT JOIN dbo.Admissions a
    ON bs.Admission_ID = a.Admission_ID
WHERE a.Admission_ID IS NULL
UNION ALL
SELECT
    'Bed_Stays -> Beds',
    COUNT(*)
FROM dbo.Bed_Stays bs
LEFT JOIN dbo.Beds b
    ON bs.Bed_ID = b.Bed_ID
WHERE b.Bed_ID IS NULL
UNION ALL
SELECT
    'Discharge_Readiness -> Admissions',
    COUNT(*)
FROM dbo.Discharge_Readiness dr
LEFT JOIN dbo.Admissions a
    ON dr.Admission_ID = a.Admission_ID
WHERE a.Admission_ID IS NULL;

-- Admissions without a matching patient.
SELECT
    a.Admission_ID,
    a.Patient_ID
FROM dbo.Admissions a
LEFT JOIN dbo.Patients p
    ON a.Patient_ID = p.Patient_ID
WHERE p.Patient_ID IS NULL;

-- Staff without a home unit.
SELECT
    s.Staff_ID,
    s.Home_Unit_ID
FROM dbo.Staff s
LEFT JOIN dbo.Service_Units u
    ON s.Home_Unit_ID = u.Unit_ID
WHERE u.Unit_ID IS NULL;

-- Appointments without a patient or a booked slot.
SELECT
    a.Appointment_ID,
    a.Patient_ID,
    a.Slot_ID
FROM dbo.Appointments a
LEFT JOIN dbo.Patients p
    ON a.Patient_ID = p.Patient_ID
LEFT JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
WHERE p.Patient_ID IS NULL
   OR s.Slot_ID IS NULL
   OR s.Slot_Status <> 'Booked';

-- Shifts without a staff member or unit.
SELECT
    sh.Shift_ID,
    sh.Staff_ID,
    sh.Unit_ID
FROM dbo.Staff_Shifts sh
LEFT JOIN dbo.Staff st
    ON sh.Staff_ID = st.Staff_ID
LEFT JOIN dbo.Service_Units su
    ON sh.Unit_ID = su.Unit_ID
WHERE st.Staff_ID IS NULL
   OR su.Unit_ID IS NULL;

-- Costs without a department.
SELECT
    oc.Cost_ID,
    oc.Department_ID
FROM dbo.Operational_Costs oc
LEFT JOIN dbo.Departments d
    ON oc.Department_ID = d.Department_ID
WHERE d.Department_ID IS NULL;

-- 3. Admissions, bed stays and readiness

-- Admissions and distinct patients.
SELECT
    COUNT(*) AS Total_Admissions,
    COUNT(DISTINCT Admission_ID) AS Unique_Admissions,
    COUNT(DISTINCT Patient_ID) AS Unique_Patients
FROM dbo.Admissions;

-- Missing admission fields, including discharge timestamps.
SELECT
    SUM(CASE WHEN Admission_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Admission_ID,
    SUM(CASE WHEN Patient_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Patient_ID,
    SUM(CASE WHEN Initial_Unit_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Unit_ID,
    SUM(CASE WHEN Admission_DateTime IS NULL THEN 1 ELSE 0 END)
        AS Missing_Admission_Date,
    SUM(CASE WHEN Discharge_DateTime IS NULL THEN 1 ELSE 0 END)
        AS Missing_Discharge_Date
FROM dbo.Admissions;

-- Discharges before admission.
SELECT *
FROM dbo.Admissions
WHERE Discharge_DateTime < Admission_DateTime;

-- One admission can have multiple bed stays.
SELECT
    COUNT(*) AS Total_Bed_Stays,
    COUNT(DISTINCT Bed_Stay_ID) AS Unique_Bed_Stays,
    COUNT(DISTINCT Admission_ID) AS Unique_Admissions
FROM dbo.Bed_Stays;

-- Duplicate stay identifiers, not repeated admission identifiers.
SELECT
    Bed_Stay_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Bed_Stays
GROUP BY Bed_Stay_ID
HAVING COUNT(*) > 1;

-- Missing bed-stay fields.
SELECT
    SUM(CASE WHEN Bed_Stay_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Bed_Stay_ID,
    SUM(CASE WHEN Admission_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Admission_ID,
    SUM(CASE WHEN Bed_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Bed_ID,
    SUM(CASE WHEN Stay_Start IS NULL THEN 1 ELSE 0 END)
        AS Missing_Stay_Start,
    SUM(CASE WHEN Stay_End IS NULL THEN 1 ELSE 0 END)
        AS Missing_Stay_End
FROM dbo.Bed_Stays;

-- Bed stays ending before they start.
SELECT *
FROM dbo.Bed_Stays
WHERE Stay_End < Stay_Start;

-- Check each stay against the preceding stay for that admission.
WITH BedStaySequence AS (
    SELECT
        Admission_ID,
        Bed_Stay_ID,
        Bed_ID,
        Stay_Start,
        Stay_End,
        LAG(Stay_End) OVER (
            PARTITION BY Admission_ID
            ORDER BY Stay_Start, Bed_Stay_ID
        ) AS Previous_Stay_End
    FROM dbo.Bed_Stays
)
SELECT *
FROM BedStaySequence
WHERE Stay_Start < Previous_Stay_End;

-- Check each bed stay against the admission boundaries.
SELECT
    COUNT(*) AS Total_Bed_Stays,
    SUM(CASE
        WHEN bs.Stay_Start < a.Admission_DateTime
        THEN 1 ELSE 0
    END) AS Stays_Before_Admission,
    SUM(CASE
        WHEN bs.Stay_End > a.Discharge_DateTime
        THEN 1 ELSE 0
    END) AS Stays_After_Discharge,
    SUM(CASE
        WHEN bs.Stay_End < bs.Stay_Start
        THEN 1 ELSE 0
    END) AS Invalid_Stay_Dates
FROM dbo.Bed_Stays AS bs
INNER JOIN dbo.Admissions AS a
    ON bs.Admission_ID = a.Admission_ID;

-- Readiness records and admissions covered.
SELECT
    COUNT(*) AS Total_Readiness_Records,
    COUNT(DISTINCT Readiness_ID) AS Unique_Readiness_IDs,
    COUNT(DISTINCT Admission_ID) AS Unique_Admissions
FROM dbo.Discharge_Readiness;

-- Missing reasons are expected for most short delays.
SELECT
    SUM(CASE WHEN Readiness_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Readiness_ID,
    SUM(CASE WHEN Admission_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Admission_ID,
    SUM(CASE WHEN Ready_DateTime IS NULL THEN 1 ELSE 0 END)
        AS Missing_Ready_Date,
    SUM(CASE WHEN Delay_Hours IS NULL THEN 1 ELSE 0 END)
        AS Missing_Delay_Hours,
    SUM(CASE WHEN Delay_Reason IS NULL THEN 1 ELSE 0 END)
        AS Missing_Delay_Reason
FROM dbo.Discharge_Readiness;

-- Readiness must occur within the admission.
SELECT
    r.Readiness_ID,
    r.Admission_ID,
    a.Admission_DateTime,
    r.Ready_DateTime,
    a.Discharge_DateTime
FROM dbo.Discharge_Readiness r
INNER JOIN dbo.Admissions a
    ON r.Admission_ID = a.Admission_ID
WHERE
    r.Ready_DateTime < a.Admission_DateTime
    OR r.Ready_DateTime > a.Discharge_DateTime;

-- Negative delays.
SELECT *
FROM dbo.Discharge_Readiness
WHERE Delay_Hours < 0;

-- Compare stored delay with timestamps using a 0.01-hour tolerance.
SELECT
    r.Readiness_ID,
    r.Admission_ID,
    r.Delay_Hours AS Recorded_Delay_Hours,
    CAST(
        DATEDIFF_BIG(
            SECOND,
            r.Ready_DateTime,
            a.Discharge_DateTime
        ) / 3600.0
        AS DECIMAL(9,2)
    ) AS Calculated_Delay_Hours
FROM dbo.Discharge_Readiness r
INNER JOIN dbo.Admissions a
    ON r.Admission_ID = a.Admission_ID
WHERE ABS(
    r.Delay_Hours -
    DATEDIFF_BIG(
        SECOND,
        r.Ready_DateTime,
        a.Discharge_DateTime
    ) / 3600.0
) > 0.01;

-- Missing reasons by recorded four-hour threshold.
SELECT
    CASE
        WHEN Delay_Hours < 4 THEN 'Under 4 hours'
        ELSE '4 hours or more'
    END AS Delay_Category,
    COUNT(*) AS Total_Records,
    SUM(
        CASE WHEN Delay_Reason IS NULL
        THEN 1 ELSE 0 END
    ) AS Missing_Delay_Reason
FROM dbo.Discharge_Readiness
GROUP BY
    CASE
        WHEN Delay_Hours < 4 THEN 'Under 4 hours'
        ELSE '4 hours or more'
    END;

-- Compare unrounded timestamps for records at or above four hours without a reason.
SELECT
    r.Readiness_ID,
    r.Admission_ID,
    r.Delay_Hours AS Recorded_Delay_Hours,
    DATEDIFF_BIG(
        SECOND,
        r.Ready_DateTime,
        a.Discharge_DateTime
    ) / 3600.0 AS Actual_Delay_Hours
FROM dbo.Discharge_Readiness r
INNER JOIN dbo.Admissions a
    ON r.Admission_ID = a.Admission_ID
WHERE r.Delay_Hours >= 4
  AND r.Delay_Reason IS NULL;

-- Count admissions with multiple bed stays. Transfers are not duplicate admissions.
SELECT COUNT(*) AS Admissions_With_Multiple_Stays
FROM (
    SELECT Admission_ID
    FROM dbo.Bed_Stays
    GROUP BY Admission_ID
    HAVING COUNT(*) > 1
) AS Transfers;

-- 4. Daily inpatient occupancy

-- Record count and date range.
SELECT
    COUNT(*) AS Total_Records,
    COUNT(DISTINCT Occupancy_ID) AS Unique_Records,
    COUNT(DISTINCT Unit_ID) AS Units_Reported,
    MIN(Report_Date) AS First_Report_Date,
    MAX(Report_Date) AS Last_Report_Date
FROM dbo.Bed_Occupancy_Daily;

-- Missing occupancy fields.
SELECT
    SUM(CASE WHEN Occupancy_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Occupancy_ID,
    SUM(CASE WHEN Unit_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Unit_ID,
    SUM(CASE WHEN Report_Date IS NULL THEN 1 ELSE 0 END)
        AS Missing_Report_Date,
    SUM(CASE WHEN Commissioned_Beds IS NULL THEN 1 ELSE 0 END)
        AS Missing_Commissioned_Beds,
    SUM(CASE WHEN Closed_Beds IS NULL THEN 1 ELSE 0 END)
        AS Missing_Closed_Beds,
    SUM(CASE WHEN Available_Beds IS NULL THEN 1 ELSE 0 END)
        AS Missing_Available_Beds,
    SUM(CASE WHEN Occupied_Beds IS NULL THEN 1 ELSE 0 END)
        AS Missing_Occupied_Beds
FROM dbo.Bed_Occupancy_Daily;

-- Duplicate occupancy identifiers.
SELECT
    Occupancy_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Bed_Occupancy_Daily
GROUP BY Occupancy_ID
HAVING COUNT(*) > 1;

-- Duplicate unit-day pairs.
SELECT
    Unit_ID,
    Report_Date,
    COUNT(*) AS Duplicate_Count
FROM dbo.Bed_Occupancy_Daily
GROUP BY Unit_ID, Report_Date
HAVING COUNT(*) > 1;

-- Capacity arithmetic and occupancy bounds.
SELECT
    Occupancy_ID,
    Unit_ID,
    Report_Date,
    Commissioned_Beds,
    Closed_Beds,
    Available_Beds,
    Occupied_Beds
FROM dbo.Bed_Occupancy_Daily
WHERE Available_Beds <> Commissioned_Beds - Closed_Beds
   OR Occupied_Beds > Available_Beds
   OR Occupied_Beds < 0
   OR Closed_Beds < 0
   OR Available_Beds < 0
   OR Commissioned_Beds < 0;

-- Each inpatient unit should report all 731 days in 2024–2025.
SELECT
    Unit_ID,
    COUNT(*) AS Reporting_Days,
    MIN(Report_Date) AS First_Report,
    MAX(Report_Date) AS Last_Report
FROM dbo.Bed_Occupancy_Daily
GROUP BY Unit_ID
HAVING COUNT(*) <> 731
    OR MIN(Report_Date) <> '2024-01-01'
    OR MAX(Report_Date) <> '2025-12-31';

-- Check inpatient unit assignment.
SELECT
    b.Occupancy_ID,
    b.Unit_ID,
    s.Unit_Type
FROM dbo.Bed_Occupancy_Daily b
LEFT JOIN dbo.Service_Units s
    ON b.Unit_ID = s.Unit_ID
WHERE s.Unit_ID IS NULL
   OR s.Unit_Type <> 'Inpatient';

-- Calculate occupancy from summed midnight census counts, not mean daily percentages.
SELECT
    SUM(Occupied_Beds) AS Total_Occupied_Bed_Days,
    SUM(Available_Beds) AS Total_Available_Bed_Days,
    CAST(
        100.0 * SUM(Occupied_Beds)
        / NULLIF(SUM(Available_Beds), 0)
        AS DECIMAL(5,2)
    ) AS Occupancy_Rate_Pct
FROM dbo.Bed_Occupancy_Daily;

-- Reconcile commissioned beds with the bed register by unit.
WITH Bed_Counts AS (
    SELECT
        Unit_ID,
        COUNT(*) AS Beds_In_Register
    FROM dbo.Beds
    GROUP BY Unit_ID
),
Reported_Capacity AS (
    SELECT
        Unit_ID,
        MIN(Commissioned_Beds) AS Min_Commissioned,
        MAX(Commissioned_Beds) AS Max_Commissioned
    FROM dbo.Bed_Occupancy_Daily
    GROUP BY Unit_ID
)
SELECT
    s.Unit_ID,
    s.Unit_Name,
    b.Beds_In_Register,
    r.Min_Commissioned,
    r.Max_Commissioned
FROM dbo.Service_Units s
JOIN Bed_Counts b
    ON s.Unit_ID = b.Unit_ID
JOIN Reported_Capacity r
    ON s.Unit_ID = r.Unit_ID
WHERE b.Beds_In_Register <> r.Min_Commissioned
   OR b.Beds_In_Register <> r.Max_Commissioned;

-- 5. Outpatient bookings and capacity

-- Appointment slot counts and scheduled date range.
SELECT
    COUNT(*) AS Total_Slots,
    COUNT(DISTINCT Slot_ID) AS Unique_Slots,
    COUNT(DISTINCT Unit_ID) AS Outpatient_Units,
    MIN(Slot_Start) AS Earliest_Slot,
    MAX(Slot_Start) AS Latest_Slot
FROM dbo.Appointment_Slots;

-- Missing slot fields.
SELECT
    SUM(CASE WHEN Slot_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Slot_ID,
    SUM(CASE WHEN Unit_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Unit_ID,
    SUM(CASE WHEN Slot_Start IS NULL THEN 1 ELSE 0 END)
        AS Missing_Slot_Start,
    SUM(CASE WHEN Slot_End IS NULL THEN 1 ELSE 0 END)
        AS Missing_Slot_End,
    SUM(CASE WHEN Slot_Status IS NULL
              OR LTRIM(RTRIM(Slot_Status)) = ''
        THEN 1 ELSE 0 END) AS Missing_Slot_Status
FROM dbo.Appointment_Slots;

-- Duplicate slot identifiers.
SELECT
    Slot_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Appointment_Slots
GROUP BY Slot_ID
HAVING COUNT(*) > 1;

-- Non-positive slot duration.
SELECT
    Slot_ID,
    Unit_ID,
    Slot_Start,
    Slot_End
FROM dbo.Appointment_Slots
WHERE Slot_End <= Slot_Start;

-- Slots outside outpatient units.
SELECT
    a.Slot_ID,
    a.Unit_ID,
    s.Unit_Type
FROM dbo.Appointment_Slots a
LEFT JOIN dbo.Service_Units s
    ON a.Unit_ID = s.Unit_ID
WHERE s.Unit_ID IS NULL
   OR s.Unit_Type <> 'Outpatient';

-- Appointments, booked slots and distinct patients.
SELECT
    COUNT(*) AS Total_Appointments,
    COUNT(DISTINCT Appointment_ID) AS Unique_Appointments,
    COUNT(DISTINCT Slot_ID) AS Unique_Booked_Slots,
    COUNT(DISTINCT Patient_ID) AS Unique_Patients,
    MIN(Booking_DateTime) AS Earliest_Booking,
    MAX(Booking_DateTime) AS Latest_Booking
FROM dbo.Appointments;

-- Cancellation fields are optional for non-cancelled appointments.
SELECT
    SUM(CASE WHEN Appointment_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Appointment_ID,
    SUM(CASE WHEN Slot_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Slot_ID,
    SUM(CASE WHEN Patient_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Patient_ID,
    SUM(CASE WHEN Booking_DateTime IS NULL THEN 1 ELSE 0 END)
        AS Missing_Booking_DateTime,
    SUM(CASE WHEN Appointment_Status IS NULL
             OR LTRIM(RTRIM(Appointment_Status)) = ''
        THEN 1 ELSE 0 END) AS Missing_Status,
    SUM(CASE WHEN Cancellation_Reason IS NULL THEN 1 ELSE 0 END)
        AS Missing_Cancellation_Reason,
    SUM(CASE WHEN Cancellation_DateTime IS NULL THEN 1 ELSE 0 END)
        AS Missing_Cancellation_DateTime
FROM dbo.Appointments;

-- Duplicate appointment identifiers.
SELECT
    Appointment_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Appointments
GROUP BY Appointment_ID
HAVING COUNT(*) > 1;

-- More than one appointment for the same slot.
SELECT
    Slot_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Appointments
GROUP BY Slot_ID
HAVING COUNT(*) > 1;

-- Bookings made after the start of the slot.
SELECT
    a.Appointment_ID,
    a.Booking_DateTime,
    s.Slot_Start
FROM dbo.Appointments a
JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
WHERE a.Booking_DateTime > s.Slot_Start;

-- Cancellation fields must agree with the outcome.
SELECT
    Appointment_ID,
    Appointment_Status,
    Cancellation_Reason,
    Cancellation_DateTime
FROM dbo.Appointments
WHERE
    (
        Appointment_Status = 'Cancelled'
        AND (
            Cancellation_Reason IS NULL
            OR LTRIM(RTRIM(Cancellation_Reason)) = ''
            OR Cancellation_DateTime IS NULL
        )
    )
    OR
    (
        Appointment_Status <> 'Cancelled'
        AND (
            Cancellation_Reason IS NOT NULL
            OR Cancellation_DateTime IS NOT NULL
        )
    );

-- Cancellations must fall between booking and scheduled start.
SELECT
    a.Appointment_ID,
    a.Booking_DateTime,
    a.Cancellation_DateTime,
    s.Slot_Start
FROM dbo.Appointments a
JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
WHERE a.Appointment_Status = 'Cancelled'
  AND (
      a.Cancellation_DateTime < a.Booking_DateTime
      OR a.Cancellation_DateTime > s.Slot_Start
  );

-- Daily capacity coverage.
SELECT
    COUNT(*) AS Total_Records,
    COUNT(DISTINCT Capacity_ID) AS Unique_Records,
    COUNT(DISTINCT Unit_ID) AS Outpatient_Units,
    MIN(Report_Date) AS First_Report_Date,
    MAX(Report_Date) AS Last_Report_Date
FROM dbo.Department_Capacity_Daily;

-- Missing capacity fields.
SELECT
    SUM(CASE WHEN Capacity_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Capacity_ID,
    SUM(CASE WHEN Unit_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Unit_ID,
    SUM(CASE WHEN Report_Date IS NULL THEN 1 ELSE 0 END)
        AS Missing_Report_Date,
    SUM(CASE WHEN Available_Slots IS NULL THEN 1 ELSE 0 END)
        AS Missing_Available_Slots,
    SUM(CASE WHEN Booked_Slots IS NULL THEN 1 ELSE 0 END)
        AS Missing_Booked_Slots,
    SUM(CASE WHEN Attended_Appointments IS NULL THEN 1 ELSE 0 END)
        AS Missing_Attended,
    SUM(CASE WHEN DNA_Appointments IS NULL THEN 1 ELSE 0 END)
        AS Missing_DNA,
    SUM(CASE WHEN Cancelled_Appointments IS NULL THEN 1 ELSE 0 END)
        AS Missing_Cancelled
FROM dbo.Department_Capacity_Daily;

-- Duplicate capacity identifiers.
SELECT
    Capacity_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Department_Capacity_Daily
GROUP BY Capacity_ID
HAVING COUNT(*) > 1;

-- Duplicate unit-day pairs.
SELECT
    Unit_ID,
    Report_Date,
    COUNT(*) AS Duplicate_Count
FROM dbo.Department_Capacity_Daily
GROUP BY Unit_ID, Report_Date
HAVING COUNT(*) > 1;

-- Negative values, overbooking or outcomes exceeding bookings.
SELECT
    Capacity_ID,
    Unit_ID,
    Report_Date,
    Available_Slots,
    Booked_Slots,
    Attended_Appointments,
    DNA_Appointments,
    Cancelled_Appointments
FROM dbo.Department_Capacity_Daily
WHERE Available_Slots < 0
   OR Booked_Slots < 0
   OR Attended_Appointments < 0
   OR DNA_Appointments < 0
   OR Cancelled_Appointments < 0
   OR Booked_Slots > Available_Slots
   OR (
       Attended_Appointments
       + DNA_Appointments
       + Cancelled_Appointments
   ) > Booked_Slots;

-- Each outpatient unit should report all 731 days.
SELECT
    Unit_ID,
    COUNT(*) AS Reporting_Days,
    MIN(Report_Date) AS First_Report,
    MAX(Report_Date) AS Last_Report
FROM dbo.Department_Capacity_Daily
GROUP BY Unit_ID
HAVING COUNT(*) <> 731
    OR MIN(Report_Date) <> '2024-01-01'
    OR MAX(Report_Date) <> '2025-12-31';

-- Capacity records outside outpatient units.
SELECT
    d.Capacity_ID,
    d.Unit_ID,
    s.Unit_Type
FROM dbo.Department_Capacity_Daily d
LEFT JOIN dbo.Service_Units s
    ON d.Unit_ID = s.Unit_ID
WHERE s.Unit_ID IS NULL
   OR s.Unit_Type <> 'Outpatient';

-- Compare each reported unit-day with the detail. A day with no slots should have zero counts.
WITH Slot_Daily AS (
    SELECT
        Unit_ID,
        CAST(Slot_Start AS DATE) AS Report_Date,
        COUNT(*) AS Available_Slots,
        SUM(CASE WHEN Slot_Status = 'Booked'
                 THEN 1 ELSE 0 END) AS Booked_Slots
    FROM dbo.Appointment_Slots
    GROUP BY Unit_ID, CAST(Slot_Start AS DATE)
),
Appointment_Daily AS (
    SELECT
        s.Unit_ID,
        CAST(s.Slot_Start AS DATE) AS Report_Date,
        SUM(CASE WHEN a.Appointment_Status = 'Attended'
                 THEN 1 ELSE 0 END) AS Attended,
        SUM(CASE WHEN a.Appointment_Status = 'DNA'
                 THEN 1 ELSE 0 END) AS DNA,
        SUM(CASE WHEN a.Appointment_Status = 'Cancelled'
                 THEN 1 ELSE 0 END) AS Cancelled
    FROM dbo.Appointments a
    JOIN dbo.Appointment_Slots s
        ON a.Slot_ID = s.Slot_ID
    GROUP BY s.Unit_ID, CAST(s.Slot_Start AS DATE)
)
SELECT
    d.Unit_ID,
    d.Report_Date,
    d.Available_Slots,
    COALESCE(s.Available_Slots, 0) AS Actual_Available,
    d.Booked_Slots,
    COALESCE(s.Booked_Slots, 0) AS Actual_Booked,
    d.Attended_Appointments,
    COALESCE(a.Attended, 0) AS Actual_Attended,
    d.DNA_Appointments,
    COALESCE(a.DNA, 0) AS Actual_DNA,
    d.Cancelled_Appointments,
    COALESCE(a.Cancelled, 0) AS Actual_Cancelled
FROM dbo.Department_Capacity_Daily d
LEFT JOIN Slot_Daily s
    ON d.Unit_ID = s.Unit_ID
   AND d.Report_Date = s.Report_Date
LEFT JOIN Appointment_Daily a
    ON d.Unit_ID = a.Unit_ID
   AND d.Report_Date = a.Report_Date
WHERE d.Available_Slots <> COALESCE(s.Available_Slots, 0)
   OR d.Booked_Slots <> COALESCE(s.Booked_Slots, 0)
   OR d.Attended_Appointments <> COALESCE(a.Attended, 0)
   OR d.DNA_Appointments <> COALESCE(a.DNA, 0)
   OR d.Cancelled_Appointments <> COALESCE(a.Cancelled, 0);

-- Six comparisons across the full period. All differences should be zero.
WITH Slot_Totals AS (
    SELECT
        COUNT(*) AS Total_Slots,
        SUM(CASE
            WHEN Slot_Status = 'Booked'
            THEN 1 ELSE 0
        END) AS Booked_Slots
    FROM dbo.Appointment_Slots
),
Appointment_Totals AS (
    SELECT
        COUNT(*) AS Total_Appointments,
        SUM(CASE
            WHEN Appointment_Status = 'Attended'
            THEN 1 ELSE 0
        END) AS Attended_Appointments,
        SUM(CASE
            WHEN Appointment_Status = 'DNA'
            THEN 1 ELSE 0
        END) AS DNA_Appointments,
        SUM(CASE
            WHEN Appointment_Status = 'Cancelled'
            THEN 1 ELSE 0
        END) AS Cancelled_Appointments
    FROM dbo.Appointments
),
Capacity_Totals AS (
    SELECT
        SUM(Available_Slots) AS Available_Slots,
        SUM(Booked_Slots) AS Booked_Slots,
        SUM(Attended_Appointments) AS Attended_Appointments,
        SUM(DNA_Appointments) AS DNA_Appointments,
        SUM(Cancelled_Appointments) AS Cancelled_Appointments
    FROM dbo.Department_Capacity_Daily
)
SELECT
    'Total available slots' AS Metric,
    s.Total_Slots AS Detailed_Table_Total,
    c.Available_Slots AS Capacity_Table_Total,
    s.Total_Slots - c.Available_Slots AS Difference
FROM Slot_Totals s
CROSS JOIN Capacity_Totals c
UNION ALL
SELECT
    'Booked slots',
    s.Booked_Slots,
    c.Booked_Slots,
    s.Booked_Slots - c.Booked_Slots
FROM Slot_Totals s
CROSS JOIN Capacity_Totals c
UNION ALL
SELECT
    'Attended appointments',
    a.Attended_Appointments,
    c.Attended_Appointments,
    a.Attended_Appointments - c.Attended_Appointments
FROM Appointment_Totals a
CROSS JOIN Capacity_Totals c
UNION ALL
SELECT
    'DNA appointments',
    a.DNA_Appointments,
    c.DNA_Appointments,
    a.DNA_Appointments - c.DNA_Appointments
FROM Appointment_Totals a
CROSS JOIN Capacity_Totals c
UNION ALL
SELECT
    'Cancelled appointments',
    a.Cancelled_Appointments,
    c.Cancelled_Appointments,
    a.Cancelled_Appointments - c.Cancelled_Appointments
FROM Appointment_Totals a
CROSS JOIN Capacity_Totals c
UNION ALL
SELECT
    'Total booked appointments',
    a.Total_Appointments,
    c.Booked_Slots,
    a.Total_Appointments - c.Booked_Slots
FROM Appointment_Totals a
CROSS JOIN Capacity_Totals c;

-- 6. Workforce and non-pay expenditure

-- Shift coverage by staff member, unit and date.
SELECT
    COUNT(*) AS Total_Shifts,
    COUNT(DISTINCT Shift_ID) AS Unique_Shifts,
    COUNT(DISTINCT Staff_ID) AS Staff_Members,
    COUNT(DISTINCT Unit_ID) AS Units_Covered,
    MIN(Shift_Start) AS Earliest_Shift,
    MAX(Shift_Start) AS Latest_Shift
FROM dbo.Staff_Shifts;

-- Missing shift fields.
SELECT
    SUM(CASE WHEN Shift_ID IS NULL THEN 1 ELSE 0 END) AS Missing_Shift_ID,
    SUM(CASE WHEN Staff_ID IS NULL THEN 1 ELSE 0 END) AS Missing_Staff_ID,
    SUM(CASE WHEN Unit_ID IS NULL THEN 1 ELSE 0 END) AS Missing_Unit_ID,
    SUM(CASE WHEN Shift_Start IS NULL THEN 1 ELSE 0 END) AS Missing_Start,
    SUM(CASE WHEN Shift_End IS NULL THEN 1 ELSE 0 END) AS Missing_End,
    SUM(CASE WHEN Shift_Type IS NULL OR LTRIM(RTRIM(Shift_Type)) = ''
             THEN 1 ELSE 0 END) AS Missing_Shift_Type,
    SUM(CASE WHEN Paid_Hours IS NULL THEN 1 ELSE 0 END) AS Missing_Paid_Hours,
    SUM(CASE WHEN Applied_Hourly_Rate IS NULL THEN 1 ELSE 0 END) AS Missing_Rate,
    SUM(CASE WHEN Shift_Cost IS NULL THEN 1 ELSE 0 END) AS Missing_Cost
FROM dbo.Staff_Shifts;

-- Duplicate shift identifiers.
SELECT
    Shift_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Staff_Shifts
GROUP BY Shift_ID
HAVING COUNT(*) > 1;

-- Check shift times and financial values.
SELECT
    Shift_ID,
    Staff_ID,
    Shift_Start,
    Shift_End,
    Paid_Hours,
    Applied_Hourly_Rate,
    Shift_Cost
FROM dbo.Staff_Shifts
WHERE Shift_End <= Shift_Start
   OR Paid_Hours <= 0
   OR Applied_Hourly_Rate < 0
   OR Shift_Cost < 0;

-- Compare recorded shift cost with rounded hours multiplied by hourly rate.
SELECT
    Shift_ID,
    Paid_Hours,
    Applied_Hourly_Rate,
    Shift_Cost,
    ROUND(Paid_Hours * Applied_Hourly_Rate, 2) AS Calculated_Cost
FROM dbo.Staff_Shifts
WHERE ABS(
    Shift_Cost - ROUND(Paid_Hours * Applied_Hourly_Rate, 2)
) > 0.01;

-- Compare elapsed time with paid hours.
SELECT
    Shift_ID,
    Staff_ID,
    Shift_Type,
    Shift_Start,
    Shift_End,
    Paid_Hours,
    CAST(
        DATEDIFF(MINUTE, Shift_Start, Shift_End) / 60.0
        AS DECIMAL(8,2)
    ) AS Actual_Duration_Hours
FROM dbo.Staff_Shifts
WHERE ABS(
    Paid_Hours -
    DATEDIFF(MINUTE, Shift_Start, Shift_End) / 60.0
) > 0.02;

-- Overlapping consecutive shifts for the same staff member. Count pairs, not staff.
WITH Ordered_Shifts AS (
    SELECT
        Shift_ID,
        Staff_ID,
        Unit_ID,
        Shift_Type,
        Shift_Start,
        Shift_End,
        LEAD(Unit_ID) OVER (
            PARTITION BY Staff_ID
            ORDER BY Shift_Start, Shift_ID
        ) AS Next_Unit_ID,
        LEAD(Shift_Type) OVER (
            PARTITION BY Staff_ID
            ORDER BY Shift_Start, Shift_ID
        ) AS Next_Shift_Type,
        LEAD(Shift_Start) OVER (
            PARTITION BY Staff_ID
            ORDER BY Shift_Start, Shift_ID
        ) AS Next_Shift_Start
    FROM dbo.Staff_Shifts
),
Overlaps AS (
    SELECT
        *,
        DATEDIFF(
            MINUTE,
            Next_Shift_Start,
            Shift_End
        ) AS Overlap_Minutes
    FROM Ordered_Shifts
    WHERE Shift_End > Next_Shift_Start
)
SELECT
    Shift_Type,
    Next_Shift_Type,
    CASE
        WHEN Unit_ID = Next_Unit_ID THEN 'Same Unit'
        ELSE 'Different Unit'
    END AS Unit_Relationship,
    COUNT(*) AS Overlapping_Pairs,
    MIN(Overlap_Minutes) AS Min_Overlap_Minutes,
    MAX(Overlap_Minutes) AS Max_Overlap_Minutes
FROM Overlaps
GROUP BY
    Shift_Type,
    Next_Shift_Type,
    CASE
        WHEN Unit_ID = Next_Unit_ID THEN 'Same Unit'
        ELSE 'Different Unit'
    END
ORDER BY Overlapping_Pairs DESC;

-- Monthly cost coverage.
SELECT
    COUNT(*) AS Total_Records,
    COUNT(DISTINCT Cost_ID) AS Unique_Cost_IDs,
    COUNT(DISTINCT Department_ID) AS Departments,
    MIN(Cost_Month) AS Earliest_Month,
    MAX(Cost_Month) AS Latest_Month
FROM dbo.Operational_Costs;

-- Missing operating-cost fields.
SELECT
    SUM(CASE WHEN Cost_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Cost_ID,
    SUM(CASE WHEN Department_ID IS NULL THEN 1 ELSE 0 END)
        AS Missing_Department_ID,
    SUM(CASE WHEN Cost_Month IS NULL THEN 1 ELSE 0 END)
        AS Missing_Cost_Month,
    SUM(CASE WHEN Cost_Category IS NULL
              OR LTRIM(RTRIM(Cost_Category)) = ''
             THEN 1 ELSE 0 END)
        AS Missing_Category,
    SUM(CASE WHEN Amount_GBP IS NULL THEN 1 ELSE 0 END)
        AS Missing_Amount,
    SUM(CASE WHEN Cost_Behaviour IS NULL
              OR LTRIM(RTRIM(Cost_Behaviour)) = ''
             THEN 1 ELSE 0 END)
        AS Missing_Cost_Behaviour
FROM dbo.Operational_Costs;

-- Duplicate cost identifiers.
SELECT
    Cost_ID,
    COUNT(*) AS Duplicate_Count
FROM dbo.Operational_Costs
GROUP BY Cost_ID
HAVING COUNT(*) > 1;

-- Negative amounts or invalid month dates.
SELECT *
FROM dbo.Operational_Costs
WHERE Amount_GBP < 0
   OR Cost_Month < '2024-01-01'
   OR Cost_Month >= '2026-01-01'
   OR DAY(Cost_Month) <> 1;

-- Total non-pay expenditure in GBP.
SELECT
    COUNT(*) AS Total_Cost_Records,
    SUM(Amount_GBP) AS Total_Non_Pay_Cost_GBP,
    CAST(AVG(Amount_GBP) AS DECIMAL(14,2))
        AS Average_Cost_Per_Record_GBP
FROM dbo.Operational_Costs;

-- 7. Power BI view checks. These queries require the 11 reporting views to exist.

-- Duplicate hospital IDs in the reporting dimension.
SELECT
    Hospital_ID,
    COUNT(*) AS Record_Count
FROM dbo.vw_Dim_Hospital
GROUP BY Hospital_ID
HAVING COUNT(*) > 1;

-- Duplicate department IDs in the reporting dimension.
SELECT
    Department_ID,
    COUNT(*) AS Record_Count
FROM dbo.vw_Dim_Department
GROUP BY Department_ID
HAVING COUNT(*) > 1;

-- Duplicate service-unit IDs in the reporting dimension.
SELECT
    Unit_ID,
    COUNT(*) AS Record_Count
FROM dbo.vw_Dim_Service_Unit
GROUP BY Unit_ID
HAVING COUNT(*) > 1;

-- The final calendar has 762 dates, including January 2026.
SELECT
    COUNT(*) AS Total_Dates,
    COUNT(DISTINCT [Date]) AS Unique_Dates,
    MIN([Date]) AS Earliest_Date,
    MAX([Date]) AS Latest_Date
FROM dbo.vw_Dim_Date;

-- Duplicate calendar dates.
SELECT
    [Date],
    COUNT(*) AS Record_Count
FROM dbo.vw_Dim_Date
GROUP BY [Date]
HAVING COUNT(*) > 1;

-- Admission fact coverage.
SELECT
    COUNT(*) AS Total_Admissions,
    COUNT(DISTINCT Admission_ID)
        AS Unique_Admissions,
    MIN(Admission_Date) AS Earliest_Admission,
    MAX(Admission_Date) AS Latest_Admission
FROM dbo.vw_Fact_Admissions;

-- Missing or invalid length of stay.
SELECT
    SUM(
        CASE WHEN Length_Of_Stay_Days IS NULL
        THEN 1 ELSE 0 END
    ) AS Missing_Length_Of_Stay,
    SUM(
        CASE WHEN Length_Of_Stay_Days < 0
        THEN 1 ELSE 0 END
    ) AS Negative_Length_Of_Stay,
    CAST(
        AVG(Length_Of_Stay_Days)
        AS DECIMAL(10,2)
    ) AS Average_Length_Of_Stay_Days
FROM dbo.vw_Fact_Admissions;

-- Occupancy fact coverage.
SELECT
    COUNT(*) AS Total_Records,
    COUNT(DISTINCT Unit_ID) AS Total_Units,
    MIN(Activity_Date) AS Earliest_Date,
    MAX(Activity_Date) AS Latest_Date
FROM dbo.vw_Fact_Bed_Occupancy;

-- Outpatient unit-day coverage.
SELECT
    COUNT(*) AS Total_Records,
    COUNT(DISTINCT Unit_ID) AS Total_Units,
    MIN(Activity_Date) AS Earliest_Date,
    MAX(Activity_Date) AS Latest_Date
FROM dbo.vw_Fact_Outpatient_Activity;

-- Staffing fact coverage.
SELECT
    COUNT(*) AS Total_Shifts,
    COUNT(DISTINCT Shift_ID) AS Unique_Shifts,
    COUNT(DISTINCT Staff_ID) AS Staff_With_Shifts,
    MIN(Activity_Date) AS Earliest_Date,
    MAX(Activity_Date) AS Latest_Date
FROM dbo.vw_Fact_Staffing;

-- Operating cost coverage.
SELECT
    COUNT(*) AS Total_Cost_Records,
    COUNT(DISTINCT Cost_ID) AS Unique_Cost_Records,
    COUNT(DISTINCT Department_ID) AS Total_Departments,
    MIN(Cost_Date) AS Earliest_Date,
    MAX(Cost_Date) AS Latest_Date
FROM dbo.vw_Fact_Operational_Costs;

-- Duplicate department, month and cost category combinations.
SELECT
    Department_ID,
    Cost_Date,
    Cost_Category,
    COUNT(*) AS Record_Count
FROM dbo.vw_Fact_Operational_Costs
GROUP BY
    Department_ID,
    Cost_Date,
    Cost_Category
HAVING COUNT(*) > 1;

-- Readiness fact coverage.
SELECT
    COUNT(*) AS Total_Records,
    COUNT(DISTINCT Readiness_ID) AS Unique_Records,
    COUNT(DISTINCT Admission_ID) AS Admissions_With_Readiness,
    MIN(Readiness_Date) AS Earliest_Date,
    MAX(Readiness_Date) AS Latest_Date
FROM dbo.vw_Fact_Discharge_Readiness;

-- Recorded delay totals and thresholds.
SELECT
    COUNT(*) AS Total_Records,
    CAST(
        SUM(Delay_Hours) AS DECIMAL(18,2)
    ) AS Total_Delay_Hours,
    CAST(
        AVG(Delay_Hours) AS DECIMAL(18,2)
    ) AS Average_Delay_Hours,
    SUM(
        CASE WHEN Delay_Hours >= 4
        THEN 1 ELSE 0 END
    ) AS Delays_4_Hours_Or_More,
    SUM(
        CASE WHEN Delay_Hours >= 12
        THEN 1 ELSE 0 END
    ) AS Delays_12_Hours_Or_More
FROM dbo.vw_Fact_Discharge_Readiness;

-- Readiness dates extend beyond the core activity period.
SELECT
    YEAR(Readiness_Date) AS Readiness_Year,
    COUNT(*) AS Total_Records,
    CAST(SUM(Delay_Hours) AS DECIMAL(18,2))
        AS Total_Delay_Hours
FROM dbo.vw_Fact_Discharge_Readiness
GROUP BY YEAR(Readiness_Date)
ORDER BY Readiness_Year;

-- Readiness dates outside the calendar.
SELECT
    COUNT(*) AS Unmatched_Readiness_Dates
FROM dbo.vw_Fact_Discharge_Readiness dr
LEFT JOIN dbo.vw_Dim_Date dt
    ON dr.Readiness_Date = dt.[Date]
WHERE dt.[Date] IS NULL;

-- Cancellation fact coverage.
SELECT
    COUNT(*) AS Total_Cancellations,
    COUNT(DISTINCT Appointment_ID)
        AS Unique_Appointments,
    MIN(Appointment_Date) AS Earliest_Appointment,
    MAX(Appointment_Date) AS Latest_Appointment
FROM dbo.vw_Fact_Outpatient_Cancellations;

-- Missing cancellation details or negative notice.
SELECT
    SUM(
        CASE
            WHEN Cancellation_DateTime IS NULL
            THEN 1 ELSE 0
        END
    ) AS Missing_Cancellation_Dates,
    SUM(
        CASE
            WHEN Cancellation_Reason IS NULL
            THEN 1 ELSE 0
        END
    ) AS Missing_Cancellation_Reasons,
    SUM(
        CASE
            WHEN Cancellation_Notice_Hours < 0
            THEN 1 ELSE 0
        END
    ) AS Negative_Notice_Hours
FROM dbo.vw_Fact_Outpatient_Cancellations;

-- 8. Constraint implementation: reference only. Do not replay the original import repairs.

-- The following definitions document the final keys. They are deliberately commented out.
-- Primary keys were already present on the imported tables. Data types were aligned before adding foreign keys.
-- ALTER TABLE dbo.Departments ADD CONSTRAINT PK_Departments PRIMARY KEY (Department_ID);
-- ALTER TABLE dbo.Staff ADD CONSTRAINT FK_Staff_Service_Units FOREIGN KEY (Home_Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Beds ADD CONSTRAINT FK_Beds_Service_Units FOREIGN KEY (Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Admissions ADD CONSTRAINT FK_Admissions_Patients FOREIGN KEY (Patient_ID) REFERENCES dbo.Patients(Patient_ID);
-- ALTER TABLE dbo.Bed_Occupancy_Daily ADD CONSTRAINT FK_Bed_Occupancy_Service_Units FOREIGN KEY (Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Bed_Occupancy_Daily ADD CONSTRAINT UQ_Bed_Occupancy_Unit_Date UNIQUE (Unit_ID, Report_Date);
-- ALTER TABLE dbo.Appointment_Slots ADD CONSTRAINT FK_Appointment_Slots_Service_Units FOREIGN KEY (Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Appointments ADD CONSTRAINT FK_Appointments_Appointment_Slots FOREIGN KEY (Slot_ID) REFERENCES dbo.Appointment_Slots(Slot_ID);
-- ALTER TABLE dbo.Appointments ADD CONSTRAINT FK_Appointments_Patients FOREIGN KEY (Patient_ID) REFERENCES dbo.Patients(Patient_ID);
-- ALTER TABLE dbo.Appointments ADD CONSTRAINT UQ_Appointments_Slot_ID UNIQUE (Slot_ID);
-- ALTER TABLE dbo.Department_Capacity_Daily ADD CONSTRAINT FK_Department_Capacity_Service_Units FOREIGN KEY (Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Department_Capacity_Daily ADD CONSTRAINT UQ_Department_Capacity_Unit_Date UNIQUE (Unit_ID, Report_Date);
-- ALTER TABLE dbo.Staff_Shifts ADD CONSTRAINT FK_Staff_Shifts_Staff FOREIGN KEY (Staff_ID) REFERENCES dbo.Staff(Staff_ID);
-- ALTER TABLE dbo.Staff_Shifts ADD CONSTRAINT FK_Staff_Shifts_Service_Units FOREIGN KEY (Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Operational_Costs ADD CONSTRAINT FK_Operational_Costs_Departments FOREIGN KEY (Department_ID) REFERENCES dbo.Departments(Department_ID);
-- ALTER TABLE dbo.Service_Units ADD CONSTRAINT FK_Service_Units_Departments FOREIGN KEY (Department_ID) REFERENCES dbo.Departments(Department_ID);
-- ALTER TABLE dbo.Departments ADD CONSTRAINT FK_Departments_Hospitals FOREIGN KEY (Hospital_ID) REFERENCES dbo.Hospitals(Hospital_ID);
-- ALTER TABLE dbo.Admissions ADD CONSTRAINT FK_Admissions_Service_Units FOREIGN KEY (Initial_Unit_ID) REFERENCES dbo.Service_Units(Unit_ID);
-- ALTER TABLE dbo.Bed_Stays ADD CONSTRAINT FK_Bed_Stays_Admissions FOREIGN KEY (Admission_ID) REFERENCES dbo.Admissions(Admission_ID);
-- ALTER TABLE dbo.Bed_Stays ADD CONSTRAINT FK_Bed_Stays_Beds FOREIGN KEY (Bed_ID) REFERENCES dbo.Beds(Bed_ID);
-- ALTER TABLE dbo.Discharge_Readiness ADD CONSTRAINT FK_Discharge_Readiness_Admissions FOREIGN KEY (Admission_ID) REFERENCES dbo.Admissions(Admission_ID);
