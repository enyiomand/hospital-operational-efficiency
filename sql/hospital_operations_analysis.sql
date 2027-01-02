-- Hospital Operations Analytics | SQL Server
-- Synthetic NHS-style data. Select the project database in SSMS first.
-- Read-only analysis. Rates in this file are percentages, not fractions.
-- The source tables cover 2024–2025 activity, with some readiness dates in 2026.

-- 1. Admissions and inpatient flow

-- Admissions by hospital and type, attributed to the initial unit.
SELECT
    h.Hospital_Name,
    a.Admission_Type,
    COUNT(*) AS Total_Admissions
FROM dbo.Admissions a
JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    a.Admission_Type
ORDER BY
    h.Hospital_Name,
    Total_Admissions DESC;

-- Monthly admissions by hospital, using admission date.
SELECT
    h.Hospital_Name,
    YEAR(a.Admission_DateTime) AS Admission_Year,
    MONTH(a.Admission_DateTime) AS Admission_Month,
    COUNT(*) AS Total_Admissions,
    SUM(CASE
        WHEN a.Admission_Type = 'Emergency' THEN 1
        ELSE 0
    END) AS Emergency_Admissions,
    SUM(CASE
        WHEN a.Admission_Type = 'Elective' THEN 1
        ELSE 0
    END) AS Elective_Admissions,
    SUM(CASE
        WHEN a.Admission_Type = 'Transfer-in' THEN 1
        ELSE 0
    END) AS Transfer_In_Admissions
FROM dbo.Admissions a
JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    YEAR(a.Admission_DateTime),
    MONTH(a.Admission_DateTime)
ORDER BY
    h.Hospital_Name,
    Admission_Year,
    Admission_Month;

-- Length of stay in days for discharged admissions with valid dates.
SELECT
    h.Hospital_Name,
    a.Admission_Type,
    COUNT(*) AS Discharged_Admissions,
    CAST(
        AVG(
            DATEDIFF(
                MINUTE,
                a.Admission_DateTime,
                a.Discharge_DateTime
            ) / 1440.0
        )
        AS DECIMAL(10,2)
    ) AS Average_LOS_Days,
    CAST(
        MIN(
            DATEDIFF(
                MINUTE,
                a.Admission_DateTime,
                a.Discharge_DateTime
            ) / 1440.0
        )
        AS DECIMAL(10,2)
    ) AS Minimum_LOS_Days,
    CAST(
        MAX(
            DATEDIFF(
                MINUTE,
                a.Admission_DateTime,
                a.Discharge_DateTime
            ) / 1440.0
        )
        AS DECIMAL(10,2)
    ) AS Maximum_LOS_Days
FROM dbo.Admissions a
JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
WHERE a.Discharge_DateTime IS NOT NULL
  AND a.Discharge_DateTime >= a.Admission_DateTime
GROUP BY
    h.Hospital_Name,
    a.Admission_Type
ORDER BY
    h.Hospital_Name,
    Average_LOS_Days DESC;

-- Any positive delay, not the four-hour dashboard threshold. Denominator: readiness records.
SELECT
    h.Hospital_Name,
    COUNT(*) AS Readiness_Records,
    SUM(CASE
        WHEN dr.Delay_Hours > 0 THEN 1
        ELSE 0
    END) AS Delayed_Discharges,
    CAST(
        100.0 * SUM(CASE
            WHEN dr.Delay_Hours > 0 THEN 1
            ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(5,2)
    ) AS Delayed_Discharge_Percentage,
    CAST(
        AVG(dr.Delay_Hours)
        AS DECIMAL(10,2)
    ) AS Average_Delay_Hours,
    CAST(
        AVG(CASE
            WHEN dr.Delay_Hours > 0
            THEN dr.Delay_Hours
        END)
        AS DECIMAL(10,2)
    ) AS Average_Delay_When_Delayed_Hours,
    CAST(
        MAX(dr.Delay_Hours)
        AS DECIMAL(10,2)
    ) AS Maximum_Delay_Hours
FROM dbo.Discharge_Readiness dr
JOIN dbo.Admissions a
    ON dr.Admission_ID = a.Admission_ID
JOIN dbo.Service_Units su
    ON a.Initial_Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name
ORDER BY
    Delayed_Discharge_Percentage DESC;

-- Distribution of recorded delay hours within each hospital.
WITH Delay_Categories AS (
    SELECT
        h.Hospital_Name,
        dr.Delay_Hours,
        CASE
            WHEN dr.Delay_Hours = 0 THEN 'No delay'
            WHEN dr.Delay_Hours < 1 THEN 'Under 1 hour'
            WHEN dr.Delay_Hours < 4 THEN '1 to under 4 hours'
            WHEN dr.Delay_Hours < 12 THEN '4 to under 12 hours'
            WHEN dr.Delay_Hours < 24 THEN '12 to under 24 hours'
            ELSE '24 hours or more'
        END AS Delay_Category
    FROM dbo.Discharge_Readiness dr
    JOIN dbo.Admissions a
        ON dr.Admission_ID = a.Admission_ID
    JOIN dbo.Service_Units su
        ON a.Initial_Unit_ID = su.Unit_ID
    JOIN dbo.Departments d
        ON su.Department_ID = d.Department_ID
    JOIN dbo.Hospitals h
        ON d.Hospital_ID = h.Hospital_ID
)
SELECT
    Hospital_Name,
    Delay_Category,
    COUNT(*) AS Number_Of_Discharges,
    CAST(
        100.0 * COUNT(*) /
        NULLIF(
            SUM(COUNT(*)) OVER (PARTITION BY Hospital_Name),
            0
        )
        AS DECIMAL(6,2)
    ) AS Percentage_Of_Readiness_Records
FROM Delay_Categories
GROUP BY
    Hospital_Name,
    Delay_Category
ORDER BY
    Hospital_Name,
    CASE Delay_Category
        WHEN 'No delay' THEN 1
        WHEN 'Under 1 hour' THEN 2
        WHEN '1 to under 4 hours' THEN 3
        WHEN '4 to under 12 hours' THEN 4
        WHEN '12 to under 24 hours' THEN 5
        ELSE 6
    END;

-- Delay reasons, including records with no reason. Interpret missing reasons by duration.
SELECT
    COALESCE(
        NULLIF(LTRIM(RTRIM(dr.Delay_Reason)), ''),
        'Not recorded'
    ) AS Delay_Reason,
    COUNT(*) AS Total_Records,
    SUM(CASE
        WHEN dr.Delay_Hours >= 4 THEN 1
        ELSE 0
    END) AS Delays_4_Hours_Or_More,
    SUM(CASE
        WHEN dr.Delay_Hours >= 24 THEN 1
        ELSE 0
    END) AS Delays_24_Hours_Or_More,
    CAST(
        AVG(dr.Delay_Hours)
        AS DECIMAL(10,2)
    ) AS Average_Delay_Hours,
    CAST(
        SUM(dr.Delay_Hours)
        AS DECIMAL(14,2)
    ) AS Total_Delay_Hours
FROM dbo.Discharge_Readiness dr
GROUP BY
    COALESCE(
        NULLIF(LTRIM(RTRIM(dr.Delay_Reason)), ''),
        'Not recorded'
    )
ORDER BY
    Total_Delay_Hours DESC;

-- 2. Inpatient capacity and bed use

-- Hospital occupancy: summed occupied bed-days divided by summed available bed-days.
SELECT
    h.Hospital_Name,
    SUM(bo.Commissioned_Beds) AS Commissioned_Bed_Days,
    SUM(bo.Closed_Beds) AS Closed_Bed_Days,
    SUM(bo.Available_Beds) AS Available_Bed_Days,
    SUM(bo.Occupied_Beds) AS Occupied_Bed_Days,
    CAST(
        100.0 * SUM(bo.Occupied_Beds) /
        NULLIF(SUM(bo.Available_Beds), 0)
        AS DECIMAL(6,2)
    ) AS Bed_Occupancy_Rate
FROM dbo.Bed_Occupancy_Daily bo
JOIN dbo.Service_Units su
    ON bo.Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name
ORDER BY
    Bed_Occupancy_Rate DESC;

-- Monthly occupancy by hospital.
SELECT
    h.Hospital_Name,
    YEAR(bo.Report_Date) AS Report_Year,
    MONTH(bo.Report_Date) AS Report_Month,
    SUM(bo.Available_Beds) AS Available_Bed_Days,
    SUM(bo.Occupied_Beds) AS Occupied_Bed_Days,
    CAST(
        100.0 * SUM(bo.Occupied_Beds) /
        NULLIF(SUM(bo.Available_Beds), 0)
        AS DECIMAL(6,2)
    ) AS Bed_Occupancy_Rate
FROM dbo.Bed_Occupancy_Daily bo
JOIN dbo.Service_Units su
    ON bo.Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    YEAR(bo.Report_Date),
    MONTH(bo.Report_Date)
ORDER BY
    h.Hospital_Name,
    Report_Year,
    Report_Month;

-- Duration of individual bed stays, not the daily midnight census.
SELECT
    h.Hospital_Name,
    COUNT(*) AS Total_Bed_Stays,
    CAST(
        SUM(
            DATEDIFF(
                MINUTE,
                bs.Stay_Start,
                bs.Stay_End
            ) / 1440.0
        )
        AS DECIMAL(18,2)
    ) AS Total_Stay_Days,
    CAST(
        AVG(
            DATEDIFF(
                MINUTE,
                bs.Stay_Start,
                bs.Stay_End
            ) / 1440.0
        )
        AS DECIMAL(10,2)
    ) AS Average_Bed_Stay_Days,
    SUM(CASE
        WHEN bs.Stay_End IS NULL THEN 1
        ELSE 0
    END) AS Missing_Stay_End,
    SUM(CASE
        WHEN bs.Stay_End < bs.Stay_Start THEN 1
        ELSE 0
    END) AS Invalid_Stay_Dates
FROM dbo.Bed_Stays bs
JOIN dbo.Beds b
    ON bs.Bed_ID = b.Bed_ID
JOIN dbo.Service_Units su
    ON b.Unit_ID = su.Unit_ID
JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name
ORDER BY
    Total_Stay_Days DESC;

-- Occupancy by hospital and department.
SELECT
    h.Hospital_Name,
    d.Department_Name,
    SUM(bo.Commissioned_Beds) AS Commissioned_Bed_Days,
    SUM(bo.Available_Beds) AS Available_Bed_Days,
    SUM(bo.Occupied_Beds) AS Occupied_Bed_Days,
    CAST(
        100.0 * SUM(bo.Occupied_Beds) /
        NULLIF(SUM(bo.Available_Beds), 0)
        AS DECIMAL(6,2)
    ) AS Bed_Occupancy_Rate
FROM dbo.Bed_Occupancy_Daily bo
INNER JOIN dbo.Service_Units su
    ON bo.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    d.Department_Name
ORDER BY
    Bed_Occupancy_Rate DESC;

-- Occupancy by unit. A department can contain more than one service unit.
SELECT
    h.Hospital_Name,
    d.Department_Name,
    su.Unit_Name,
    su.Unit_Type,
    SUM(bo.Available_Beds) AS Available_Bed_Days,
    SUM(bo.Occupied_Beds) AS Occupied_Bed_Days,
    CAST(
        100.0 * SUM(bo.Occupied_Beds) /
        NULLIF(SUM(bo.Available_Beds), 0)
        AS DECIMAL(6,2)
    ) AS Bed_Occupancy_Rate
FROM dbo.Bed_Occupancy_Daily bo
INNER JOIN dbo.Service_Units su
    ON bo.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    d.Department_Name,
    su.Unit_Name,
    su.Unit_Type
ORDER BY
    Bed_Occupancy_Rate DESC;

-- 3. Outpatient performance

-- Appointment outcomes as a percentage of booked appointments.
SELECT
    Appointment_Status,
    COUNT(*) AS Total_Appointments,
    CAST(
        100.0 * COUNT(*) /
        NULLIF(
            SUM(COUNT(*)) OVER (),
            0
        )
        AS DECIMAL(6,2)
    ) AS Percentage_Of_Appointments
FROM dbo.Appointments
GROUP BY
    Appointment_Status
ORDER BY
    Total_Appointments DESC;

-- Outcome rates by hospital.
SELECT
    h.Hospital_Name,
    COUNT(*) AS Total_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'Attended'
        THEN 1 ELSE 0
    END) AS Attended_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'Cancelled'
        THEN 1 ELSE 0
    END) AS Cancelled_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'DNA'
        THEN 1 ELSE 0
    END) AS DNA_Appointments,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'Attended'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Attendance_Rate,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'Cancelled'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Cancellation_Rate,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'DNA'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS DNA_Rate
FROM dbo.Appointments a
INNER JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
INNER JOIN dbo.Service_Units su
    ON s.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name
ORDER BY
    DNA_Rate DESC;

-- Outcome rates by department.
SELECT
    h.Hospital_Name,
    d.Department_Name,
    COUNT(*) AS Total_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'Attended'
        THEN 1 ELSE 0
    END) AS Attended_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'Cancelled'
        THEN 1 ELSE 0
    END) AS Cancelled_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'DNA'
        THEN 1 ELSE 0
    END) AS DNA_Appointments,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'Attended'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Attendance_Rate,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'Cancelled'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Cancellation_Rate,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'DNA'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS DNA_Rate
FROM dbo.Appointments a
INNER JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
INNER JOIN dbo.Service_Units su
    ON s.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    d.Department_Name
ORDER BY
    DNA_Rate DESC;

-- Monthly outcomes by scheduled slot date, not booking date.
SELECT
    YEAR(s.Slot_Start) AS Appointment_Year,
    MONTH(s.Slot_Start) AS Appointment_Month,
    COUNT(*) AS Total_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'Attended'
        THEN 1 ELSE 0
    END) AS Attended_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'Cancelled'
        THEN 1 ELSE 0
    END) AS Cancelled_Appointments,
    SUM(CASE
        WHEN a.Appointment_Status = 'DNA'
        THEN 1 ELSE 0
    END) AS DNA_Appointments,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'Attended'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Attendance_Rate,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'Cancelled'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Cancellation_Rate,
    CAST(
        100.0 * SUM(CASE
            WHEN a.Appointment_Status = 'DNA'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS DNA_Rate
FROM dbo.Appointments a
INNER JOIN dbo.Appointment_Slots s
    ON a.Slot_ID = s.Slot_ID
GROUP BY
    YEAR(s.Slot_Start),
    MONTH(s.Slot_Start)
ORDER BY
    Appointment_Year,
    Appointment_Month;

-- Reasons as a percentage of all cancellations.
SELECT
    COALESCE(
        NULLIF(
            LTRIM(RTRIM(Cancellation_Reason)),
            ''
        ),
        'Not recorded'
    ) AS Cancellation_Reason,
    COUNT(*) AS Total_Cancellations,
    CAST(
        100.0 * COUNT(*) /
        NULLIF(SUM(COUNT(*)) OVER (), 0)
        AS DECIMAL(6,2)
    ) AS Percentage_Of_Cancellations
FROM dbo.Appointments
WHERE Appointment_Status = 'Cancelled'
GROUP BY
    COALESCE(
        NULLIF(
            LTRIM(RTRIM(Cancellation_Reason)),
            ''
        ),
        'Not recorded'
    )
ORDER BY
    Total_Cancellations DESC;

-- Notice is measured from cancellation to scheduled start. Sort by elapsed time.
WITH Cancellation_Notice AS (
    SELECT
        a.Appointment_ID,
        a.Cancellation_Reason,
        a.Cancellation_DateTime,
        s.Slot_Start,
        DATEDIFF(
            MINUTE,
            a.Cancellation_DateTime,
            s.Slot_Start
        ) / 60.0 AS Notice_Hours
    FROM dbo.Appointments a
    INNER JOIN dbo.Appointment_Slots s
        ON a.Slot_ID = s.Slot_ID
    WHERE a.Appointment_Status = 'Cancelled'
),
Notice_Categories AS (
    SELECT
        Appointment_ID,
        Notice_Hours,
        CASE
            WHEN Notice_Hours IS NULL
                THEN 'Missing cancellation timestamp'
            WHEN Notice_Hours < 0
                THEN 'Cancelled after scheduled start'
            WHEN Notice_Hours < 24
                THEN 'Less than 24 hours'
            WHEN Notice_Hours < 48
                THEN '24 to under 48 hours'
            WHEN Notice_Hours < 168
                THEN '2 to under 7 days'
            ELSE '7 days or more'
        END AS Notice_Category,
        CASE
            WHEN Notice_Hours IS NULL THEN 1
            WHEN Notice_Hours < 0 THEN 2
            WHEN Notice_Hours < 24 THEN 3
            WHEN Notice_Hours < 48 THEN 4
            WHEN Notice_Hours < 168 THEN 5
            ELSE 6
        END AS Sort_Order
    FROM Cancellation_Notice
)
SELECT
    Notice_Category,
    COUNT(*) AS Total_Cancellations,
    CAST(
        100.0 * COUNT(*) /
        NULLIF(SUM(COUNT(*)) OVER (), 0)
        AS DECIMAL(6,2)
    ) AS Percentage_Of_Cancellations,
    CAST(
        AVG(Notice_Hours)
        AS DECIMAL(10,2)
    ) AS Average_Notice_Hours
FROM Notice_Categories
GROUP BY
    Notice_Category,
    Sort_Order
ORDER BY
    Sort_Order;

-- Short notice means less than 24 hours before the appointment.
WITH Cancellation_Notice AS (
    SELECT
        COALESCE(
            NULLIF(LTRIM(RTRIM(a.Cancellation_Reason)), ''),
            'Not recorded'
        ) AS Cancellation_Reason,
        DATEDIFF(
            MINUTE,
            a.Cancellation_DateTime,
            s.Slot_Start
        ) / 60.0 AS Notice_Hours
    FROM dbo.Appointments a
    INNER JOIN dbo.Appointment_Slots s
        ON a.Slot_ID = s.Slot_ID
    WHERE a.Appointment_Status = 'Cancelled'
)
SELECT
    Cancellation_Reason,
    COUNT(*) AS Total_Cancellations,
    SUM(CASE
        WHEN Notice_Hours >= 0
         AND Notice_Hours < 24
        THEN 1 ELSE 0
    END) AS Short_Notice_Cancellations,
    CAST(
        100.0 * SUM(CASE
            WHEN Notice_Hours >= 0
             AND Notice_Hours < 24
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Short_Notice_Rate,
    CAST(
        AVG(Notice_Hours)
        AS DECIMAL(10,2)
    ) AS Average_Notice_Hours
FROM Cancellation_Notice
GROUP BY
    Cancellation_Reason
ORDER BY
    Short_Notice_Rate DESC;

-- Booking rate by hospital: booked slots divided by all slots.
SELECT
    h.Hospital_Name,
    COUNT(*) AS Total_Slots,
    SUM(CASE
        WHEN s.Slot_Status = 'Booked'
        THEN 1 ELSE 0
    END) AS Booked_Slots,
    SUM(CASE
        WHEN s.Slot_Status = 'Unbooked'
        THEN 1 ELSE 0
    END) AS Unbooked_Slots,
    CAST(
        100.0 * SUM(CASE
            WHEN s.Slot_Status = 'Booked'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Booking_Rate
FROM dbo.Appointment_Slots s
INNER JOIN dbo.Service_Units su
    ON s.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name
ORDER BY
    Booking_Rate DESC;

-- Booking rate by department.
SELECT
    h.Hospital_Name,
    d.Department_Name,
    COUNT(*) AS Total_Slots,
    SUM(CASE
        WHEN s.Slot_Status = 'Booked'
        THEN 1 ELSE 0
    END) AS Booked_Slots,
    SUM(CASE
        WHEN s.Slot_Status = 'Unbooked'
        THEN 1 ELSE 0
    END) AS Unbooked_Slots,
    CAST(
        100.0 * SUM(CASE
            WHEN s.Slot_Status = 'Booked'
            THEN 1 ELSE 0
        END) / NULLIF(COUNT(*), 0)
        AS DECIMAL(6,2)
    ) AS Booking_Rate
FROM dbo.Appointment_Slots s
INNER JOIN dbo.Service_Units su
    ON s.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    d.Department_Name
ORDER BY
    h.Hospital_Name,
    Booking_Rate DESC;

-- 4. Workforce and staffing costs

-- Staffing by hospital and shift type. Hourly cost is weighted by paid hours.
SELECT
    h.Hospital_Name,
    ss.Shift_Type,
    COUNT(*) AS Total_Shifts,
    CAST(
        SUM(ss.Paid_Hours)
        AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        SUM(ss.Shift_Cost)
        AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        SUM(ss.Shift_Cost) /
        NULLIF(SUM(ss.Paid_Hours), 0)
        AS DECIMAL(10,2)
    ) AS Average_Cost_Per_Hour
FROM dbo.Staff_Shifts ss
INNER JOIN dbo.Service_Units su
    ON ss.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    ss.Shift_Type
ORDER BY
    h.Hospital_Name,
    Total_Staffing_Cost DESC;

-- Non-regular work includes bank, agency and overtime shifts.
SELECT
    h.Hospital_Name,
    CAST(
        SUM(ss.Paid_Hours)
        AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        SUM(CASE
            WHEN ss.Shift_Type IN ('Bank', 'Agency', 'Overtime')
            THEN ss.Paid_Hours ELSE 0
        END)
        AS DECIMAL(18,2)
    ) AS Non_Regular_Hours,
    CAST(
        100.0 * SUM(CASE
            WHEN ss.Shift_Type IN ('Bank', 'Agency', 'Overtime')
            THEN ss.Paid_Hours ELSE 0
        END) / NULLIF(SUM(ss.Paid_Hours), 0)
        AS DECIMAL(6,2)
    ) AS Non_Regular_Hours_Percentage,
    CAST(
        SUM(ss.Shift_Cost)
        AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        SUM(CASE
            WHEN ss.Shift_Type IN ('Bank', 'Agency', 'Overtime')
            THEN ss.Shift_Cost ELSE 0
        END)
        AS DECIMAL(18,2)
    ) AS Non_Regular_Staffing_Cost,
    CAST(
        100.0 * SUM(CASE
            WHEN ss.Shift_Type IN ('Bank', 'Agency', 'Overtime')
            THEN ss.Shift_Cost ELSE 0
        END) / NULLIF(SUM(ss.Shift_Cost), 0)
        AS DECIMAL(6,2)
    ) AS Non_Regular_Cost_Percentage
FROM dbo.Staff_Shifts ss
INNER JOIN dbo.Service_Units su
    ON ss.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name
ORDER BY
    Non_Regular_Cost_Percentage DESC;

-- Departmental staffing costs and non-regular share.
SELECT
    h.Hospital_Name,
    d.Department_Name,
    COUNT(*) AS Total_Shifts,
    CAST(
        SUM(ss.Paid_Hours)
        AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        SUM(ss.Shift_Cost)
        AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        SUM(CASE
            WHEN ss.Shift_Type IN (
                'Bank', 'Agency', 'Overtime'
            )
            THEN ss.Shift_Cost ELSE 0
        END)
        AS DECIMAL(18,2)
    ) AS Non_Regular_Staffing_Cost,
    CAST(
        100.0 * SUM(CASE
            WHEN ss.Shift_Type IN (
                'Bank', 'Agency', 'Overtime'
            )
            THEN ss.Shift_Cost ELSE 0
        END) / NULLIF(SUM(ss.Shift_Cost), 0)
        AS DECIMAL(6,2)
    ) AS Non_Regular_Cost_Percentage,
    CAST(
        SUM(CASE
            WHEN ss.Shift_Type = 'Agency'
            THEN ss.Shift_Cost ELSE 0
        END)
        AS DECIMAL(18,2)
    ) AS Agency_Cost,
    CAST(
        SUM(CASE
            WHEN ss.Shift_Type = 'Overtime'
            THEN ss.Shift_Cost ELSE 0
        END)
        AS DECIMAL(18,2)
    ) AS Overtime_Cost
FROM dbo.Staff_Shifts ss
INNER JOIN dbo.Service_Units su
    ON ss.Unit_ID = su.Unit_ID
INNER JOIN dbo.Departments d
    ON su.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_Name,
    d.Department_Name
ORDER BY
    Non_Regular_Cost_Percentage DESC;

-- Shift costs by staff role and type.
SELECT
    st.Staff_Role,
    ss.Shift_Type,
    COUNT(*) AS Total_Shifts,
    CAST(
        SUM(ss.Paid_Hours)
        AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        SUM(ss.Shift_Cost)
        AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        SUM(ss.Shift_Cost) /
        NULLIF(SUM(ss.Paid_Hours), 0)
        AS DECIMAL(10,2)
    ) AS Average_Cost_Per_Hour,
    CAST(
        100.0 * SUM(ss.Shift_Cost) /
        NULLIF(
            SUM(SUM(ss.Shift_Cost))
                OVER (PARTITION BY st.Staff_Role),
            0
        )
        AS DECIMAL(6,2)
    ) AS Role_Cost_Percentage
FROM dbo.Staff_Shifts ss
INNER JOIN dbo.Staff st
    ON ss.Staff_ID = st.Staff_ID
GROUP BY
    st.Staff_Role,
    ss.Shift_Type
ORDER BY
    st.Staff_Role,
    Total_Staffing_Cost DESC;

-- Monthly staffing by shift start date.
SELECT
    YEAR(ss.Shift_Start) AS Shift_Year,
    MONTH(ss.Shift_Start) AS Shift_Month,
    ss.Shift_Type,
    COUNT(*) AS Total_Shifts,
    CAST(
        SUM(ss.Paid_Hours)
        AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        SUM(ss.Shift_Cost)
        AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        SUM(ss.Shift_Cost) /
        NULLIF(SUM(ss.Paid_Hours), 0)
        AS DECIMAL(10,2)
    ) AS Average_Cost_Per_Hour
FROM dbo.Staff_Shifts ss
GROUP BY
    YEAR(ss.Shift_Start),
    MONTH(ss.Shift_Start),
    ss.Shift_Type
ORDER BY
    Shift_Year,
    Shift_Month,
    ss.Shift_Type;

-- Annual shift costs and share of annual paid hours.
WITH Annual_Staffing AS (
    SELECT
        YEAR(Shift_Start) AS Shift_Year,
        Shift_Type,
        COUNT(*) AS Total_Shifts,
        SUM(Paid_Hours) AS Total_Paid_Hours,
        SUM(Shift_Cost) AS Total_Staffing_Cost
    FROM dbo.Staff_Shifts
    GROUP BY
        YEAR(Shift_Start),
        Shift_Type
)
SELECT
    Shift_Year,
    Shift_Type,
    Total_Shifts,
    CAST(
        Total_Paid_Hours AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        Total_Staffing_Cost AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        Total_Staffing_Cost /
        NULLIF(Total_Paid_Hours, 0)
        AS DECIMAL(10,2)
    ) AS Average_Cost_Per_Hour,
    CAST(
        100.0 * Total_Paid_Hours /
        NULLIF(
            SUM(Total_Paid_Hours)
                OVER (PARTITION BY Shift_Year),
            0
        )
        AS DECIMAL(6,2)
    ) AS Percentage_Of_Annual_Hours
FROM Annual_Staffing
ORDER BY
    Shift_Year,
    Shift_Type;

-- Aggregate by hospital and year before joining. This is whole-hospital spend per admission, not a patient cost.
WITH Annual_Admissions AS (
    SELECT
        h.Hospital_ID,
        YEAR(a.Admission_DateTime) AS Activity_Year,
        COUNT(*) AS Total_Admissions
    FROM dbo.Admissions a
    INNER JOIN dbo.Service_Units su
        ON a.Initial_Unit_ID = su.Unit_ID
    INNER JOIN dbo.Departments d
        ON su.Department_ID = d.Department_ID
    INNER JOIN dbo.Hospitals h
        ON d.Hospital_ID = h.Hospital_ID
    GROUP BY
        h.Hospital_ID,
        YEAR(a.Admission_DateTime)
),
Annual_Staffing AS (
    SELECT
        h.Hospital_ID,
        YEAR(ss.Shift_Start) AS Activity_Year,
        SUM(ss.Paid_Hours) AS Total_Paid_Hours,
        SUM(ss.Shift_Cost) AS Total_Staffing_Cost
    FROM dbo.Staff_Shifts ss
    INNER JOIN dbo.Service_Units su
        ON ss.Unit_ID = su.Unit_ID
    INNER JOIN dbo.Departments d
        ON su.Department_ID = d.Department_ID
    INNER JOIN dbo.Hospitals h
        ON d.Hospital_ID = h.Hospital_ID
    GROUP BY
        h.Hospital_ID,
        YEAR(ss.Shift_Start)
)
SELECT
    h.Hospital_Name,
    a.Activity_Year,
    a.Total_Admissions,
    CAST(
        s.Total_Paid_Hours
        AS DECIMAL(18,2)
    ) AS Total_Paid_Hours,
    CAST(
        s.Total_Staffing_Cost
        AS DECIMAL(18,2)
    ) AS Total_Staffing_Cost,
    CAST(
        s.Total_Staffing_Cost /
        NULLIF(a.Total_Admissions, 0)
        AS DECIMAL(18,2)
    ) AS Staffing_Cost_Per_Admission,
    CAST(
        s.Total_Paid_Hours /
        NULLIF(a.Total_Admissions, 0)
        AS DECIMAL(18,2)
    ) AS Paid_Hours_Per_Admission
FROM Annual_Admissions a
INNER JOIN Annual_Staffing s
    ON a.Hospital_ID = s.Hospital_ID
    AND a.Activity_Year = s.Activity_Year
INNER JOIN dbo.Hospitals h
    ON a.Hospital_ID = h.Hospital_ID
ORDER BY
    h.Hospital_Name,
    a.Activity_Year;

-- 5. Operating expenditure

-- Non-pay costs by hospital, year and category.
SELECT
    h.Hospital_Name,
    YEAR(oc.Cost_Month) AS Cost_Year,
    oc.Cost_Category,
    COUNT(*) AS Cost_Records,
    CAST(
        SUM(oc.Amount_GBP)
        AS DECIMAL(18,2)
    ) AS Total_Operational_Cost,
    CAST(
        100.0 * SUM(oc.Amount_GBP) /
        NULLIF(
            SUM(SUM(oc.Amount_GBP)) OVER (
                PARTITION BY
                    h.Hospital_ID,
                    YEAR(oc.Cost_Month)
            ), 0
        )
        AS DECIMAL(6,2)
    ) AS Percentage_Of_Hospital_Annual_Cost
FROM dbo.Operational_Costs oc
INNER JOIN dbo.Departments d
    ON oc.Department_ID = d.Department_ID
INNER JOIN dbo.Hospitals h
    ON d.Hospital_ID = h.Hospital_ID
GROUP BY
    h.Hospital_ID,
    h.Hospital_Name,
    YEAR(oc.Cost_Month),
    oc.Cost_Category
ORDER BY
    h.Hospital_Name,
    Cost_Year,
    Total_Operational_Cost DESC;

-- Combine annual staffing and non-pay costs after aggregation to avoid double counting.
WITH Annual_Staffing AS (
    SELECT
        h.Hospital_ID,
        YEAR(ss.Shift_Start) AS Cost_Year,
        SUM(ss.Shift_Cost) AS Staffing_Cost
    FROM dbo.Staff_Shifts ss
    INNER JOIN dbo.Service_Units su
        ON ss.Unit_ID = su.Unit_ID
    INNER JOIN dbo.Departments d
        ON su.Department_ID = d.Department_ID
    INNER JOIN dbo.Hospitals h
        ON d.Hospital_ID = h.Hospital_ID
    GROUP BY
        h.Hospital_ID,
        YEAR(ss.Shift_Start)
),
Annual_NonPay AS (
    SELECT
        d.Hospital_ID,
        YEAR(oc.Cost_Month) AS Cost_Year,
        SUM(oc.Amount_GBP) AS NonPay_Cost
    FROM dbo.Operational_Costs oc
    INNER JOIN dbo.Departments d
        ON oc.Department_ID = d.Department_ID
    GROUP BY
        d.Hospital_ID,
        YEAR(oc.Cost_Month)
)
SELECT
    h.Hospital_Name,
    s.Cost_Year,
    CAST(
        s.Staffing_Cost AS DECIMAL(18,2)
    ) AS Staffing_Cost,
    CAST(
        n.NonPay_Cost AS DECIMAL(18,2)
    ) AS NonPay_Cost,
    CAST(
        s.Staffing_Cost + n.NonPay_Cost
        AS DECIMAL(18,2)
    ) AS Total_Operating_Cost,
    CAST(
        100.0 * s.Staffing_Cost /
        NULLIF(s.Staffing_Cost + n.NonPay_Cost, 0)
        AS DECIMAL(6,2)
    ) AS Staffing_Cost_Percentage,
    CAST(
        100.0 * n.NonPay_Cost /
        NULLIF(s.Staffing_Cost + n.NonPay_Cost, 0)
        AS DECIMAL(6,2)
    ) AS NonPay_Cost_Percentage
FROM Annual_Staffing s
INNER JOIN Annual_NonPay n
    ON s.Hospital_ID = n.Hospital_ID
    AND s.Cost_Year = n.Cost_Year
INNER JOIN dbo.Hospitals h
    ON s.Hospital_ID = h.Hospital_ID
ORDER BY
    h.Hospital_Name,
    s.Cost_Year;

-- Whole-hospital operating expenditure divided by admissions. Costs also cover non-inpatient activity.
WITH Annual_Admissions AS (
    SELECT
        d.Hospital_ID,
        YEAR(a.Admission_DateTime) AS Activity_Year,
        COUNT(*) AS Total_Admissions
    FROM dbo.Admissions a
    INNER JOIN dbo.Service_Units su
        ON a.Initial_Unit_ID = su.Unit_ID
    INNER JOIN dbo.Departments d
        ON su.Department_ID = d.Department_ID
    GROUP BY
        d.Hospital_ID,
        YEAR(a.Admission_DateTime)
),
Annual_Staffing AS (
    SELECT
        d.Hospital_ID,
        YEAR(ss.Shift_Start) AS Activity_Year,
        SUM(ss.Shift_Cost) AS Staffing_Cost
    FROM dbo.Staff_Shifts ss
    INNER JOIN dbo.Service_Units su
        ON ss.Unit_ID = su.Unit_ID
    INNER JOIN dbo.Departments d
        ON su.Department_ID = d.Department_ID
    GROUP BY
        d.Hospital_ID,
        YEAR(ss.Shift_Start)
),
Annual_NonPay AS (
    SELECT
        d.Hospital_ID,
        YEAR(oc.Cost_Month) AS Activity_Year,
        SUM(oc.Amount_GBP) AS NonPay_Cost
    FROM dbo.Operational_Costs oc
    INNER JOIN dbo.Departments d
        ON oc.Department_ID = d.Department_ID
    GROUP BY
        d.Hospital_ID,
        YEAR(oc.Cost_Month)
)
SELECT
    h.Hospital_Name,
    a.Activity_Year,
    a.Total_Admissions,
    CAST(
        s.Staffing_Cost AS DECIMAL(18,2)
    ) AS Staffing_Cost,
    CAST(
        n.NonPay_Cost AS DECIMAL(18,2)
    ) AS NonPay_Cost,
    CAST(
        s.Staffing_Cost + n.NonPay_Cost
        AS DECIMAL(18,2)
    ) AS Total_Operating_Cost,
    CAST(
        (s.Staffing_Cost + n.NonPay_Cost)
        / NULLIF(a.Total_Admissions, 0)
        AS DECIMAL(18,2)
    ) AS Operating_Cost_Per_Admission
FROM Annual_Admissions a
INNER JOIN Annual_Staffing s
    ON a.Hospital_ID = s.Hospital_ID
    AND a.Activity_Year = s.Activity_Year
INNER JOIN Annual_NonPay n
    ON a.Hospital_ID = n.Hospital_ID
    AND a.Activity_Year = n.Activity_Year
INNER JOIN dbo.Hospitals h
    ON a.Hospital_ID = h.Hospital_ID
ORDER BY
    h.Hospital_Name,
    a.Activity_Year;
