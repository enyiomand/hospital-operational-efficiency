# Hospital Operations Analytics — Data Dictionary

This dictionary describes the implemented SQL Server schema (`dbo`), based on exported catalog metadata. Business descriptions are adapted from the original reference dictionary and operational column meanings. All data is synthetic.

## Schema summary

- 15 tables, 94 columns, 15 primary keys, 17 enabled and trusted foreign keys, and 3 unique constraints.
- No explicit CHECK constraints were present in the export. Business-rule validation was performed separately.
- Nullable columns describe schema permissions, not necessarily observed missing values.

## Tables

### Admissions

**Grain:** One admission episode.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Admission_ID` | `INT` | NO | PK | Admission episode identifier |
| `Patient_ID` | `INT` | NO | FK → Patients.Patient_ID | Synthetic patient identifier |
| `Initial_Unit_ID` | `INT` | NO | FK → Service_Units.Unit_ID | Initial service unit of admission |
| `Admission_DateTime` | `DATETIME2(7)` | NO | — | Admission start timestamp |
| `Discharge_DateTime` | `DATETIME2(7)` | YES | — | Discharge timestamp |
| `Admission_Type` | `NVARCHAR(50)` | NO | — | Emergency, elective or transfer-in admission |
| `Discharge_Destination` | `NVARCHAR(50)` | NO | — | Destination after discharge |

### Appointment_Slots

**Grain:** One bookable appointment slot.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Slot_ID` | `INT` | NO | PK | Bookable slot identifier |
| `Unit_ID` | `INT` | NO | FK → Service_Units.Unit_ID | Service unit identifier |
| `Slot_Start` | `DATETIME2(7)` | NO | — | Scheduled slot start |
| `Slot_End` | `DATETIME2(7)` | NO | — | Scheduled slot end |
| `Slot_Status` | `NVARCHAR(50)` | NO | — | Booked or unbooked status |

### Appointments

**Grain:** One appointment per booked slot.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Appointment_ID` | `INT` | NO | PK | Appointment identifier |
| `Slot_ID` | `INT` | NO | UQ: UQ_Appointments_Slot_ID; FK → Appointment_Slots.Slot_ID | Bookable slot identifier |
| `Patient_ID` | `INT` | NO | FK → Patients.Patient_ID | Synthetic patient identifier |
| `Booking_DateTime` | `DATETIME2(7)` | NO | — | Booking timestamp |
| `Appointment_Status` | `VARCHAR(50)` | NO | — | Attended, DNA or cancelled outcome |
| `Cancellation_Reason` | `VARCHAR(50)` | YES | — | Recorded cancellation reason |
| `Cancellation_DateTime` | `DATETIME2(7)` | YES | — | Cancellation timestamp |

### Bed_Occupancy_Daily

**Grain:** One unit per reporting day.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Occupancy_ID` | `INT` | NO | PK | Daily occupancy record identifier |
| `Unit_ID` | `INT` | NO | UQ: UQ_Bed_Occupancy_Unit_Date; FK → Service_Units.Unit_ID | Service unit identifier |
| `Report_Date` | `DATE` | NO | UQ: UQ_Bed_Occupancy_Unit_Date | Reporting date |
| `Commissioned_Beds` | `INT` | NO | — | Commissioned bed count |
| `Closed_Beds` | `INT` | NO | — | Closed bed count |
| `Available_Beds` | `INT` | NO | — | Available bed count |
| `Occupied_Beds` | `INT` | NO | — | Beds occupied at midnight census |

### Bed_Stays

**Grain:** One bed stay segment.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Bed_Stay_ID` | `INT` | NO | PK | Bed stay segment identifier |
| `Admission_ID` | `INT` | NO | FK → Admissions.Admission_ID | Admission episode identifier |
| `Bed_ID` | `INT` | NO | FK → Beds.Bed_ID | Physical bed identifier |
| `Stay_Start` | `DATETIME2(7)` | NO | — | Start of bed occupancy segment |
| `Stay_End` | `DATETIME2(7)` | YES | — | End of bed occupancy segment |
| `Movement_Reason` | `NVARCHAR(50)` | NO | — | Reason the bed stay segment began |

### Beds

**Grain:** One physical bed.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Bed_ID` | `INT` | NO | PK | Primary key |
| `Unit_ID` | `INT` | NO | FK → Service_Units.Unit_ID | Foreign key to inpatient Service_Units.Unit_ID |
| `Bed_Type` | `NVARCHAR(50)` | NO | — | General / Critical Care / Rehabilitation |
| `Commissioned_Date` | `DATE` | NO | — | Date bed entered service |
| `Decommissioned_Date` | `DATE` | YES | — | Blank if not permanently decommissioned |
| `Bed_Status` | `NVARCHAR(50)` | NO | — | Current inventory status; not historical daily availability |

### Department_Capacity_Daily

**Grain:** One unit per reporting day.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Capacity_ID` | `INT` | NO | PK | Daily capacity record identifier |
| `Unit_ID` | `INT` | NO | UQ: UQ_Department_Capacity_Unit_Date; FK → Service_Units.Unit_ID | Service unit identifier |
| `Report_Date` | `DATE` | NO | UQ: UQ_Department_Capacity_Unit_Date | Reporting date |
| `Available_Slots` | `INT` | NO | — | Total available slots |
| `Booked_Slots` | `INT` | NO | — | Total booked slots |
| `Attended_Appointments` | `INT` | NO | — | Count of attended appointments |
| `DNA_Appointments` | `INT` | NO | — | Count of appointments not attended |
| `Cancelled_Appointments` | `INT` | NO | — | Count of cancelled appointments |

### Departments

**Grain:** One department within a hospital.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Department_ID` | `SMALLINT` | NO | PK | Primary key |
| `Hospital_ID` | `SMALLINT` | NO | FK → Hospitals.Hospital_ID | Foreign key to Hospitals.Hospital_ID |
| `Department_Name` | `NVARCHAR(50)` | NO | — | Clinical or service department |
| `Specialty` | `NVARCHAR(50)` | NO | — | Service specialty |
| `Active_Status` | `TINYINT` | NO | — | 1 active, 0 inactive |

### Discharge_Readiness

**Grain:** One readiness record.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Readiness_ID` | `INT` | NO | PK | Discharge readiness record identifier |
| `Admission_ID` | `INT` | NO | FK → Admissions.Admission_ID | Admission episode identifier |
| `Ready_DateTime` | `DATETIME2(7)` | NO | — | Time patient was ready for discharge |
| `Delay_Reason` | `NVARCHAR(50)` | YES | — | Recorded reason for discharge delay |
| `Delay_Hours` | `FLOAT(53)` | NO | — | Hours between readiness and discharge |

### Hospitals

**Grain:** One fictional hospital.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Hospital_ID` | `SMALLINT` | NO | PK | Unique hospital identifier; primary key |
| `Hospital_Name` | `NVARCHAR(50)` | NO | — | Fictional hospital name |
| `Hospital_Type` | `NVARCHAR(50)` | NO | — | Acute / Teaching / Community / Specialist |
| `Region` | `NVARCHAR(50)` | NO | — | NHS England region (fictional location) |
| `Opening_Date` | `DATE` | NO | — | Date hospital opened |
| `Active_Status` | `TINYINT` | NO | — | 1 active, 0 inactive |

### Operational_Costs

**Grain:** One departmental monthly cost record.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Cost_ID` | `INT` | NO | PK | Operating cost record identifier |
| `Department_ID` | `SMALLINT` | NO | FK → Departments.Department_ID | Department identifier |
| `Cost_Month` | `DATE` | NO | — | Reporting month for cost |
| `Cost_Category` | `VARCHAR(50)` | NO | — | Non-staff expenditure category |
| `Amount_GBP` | `DECIMAL(14,2)` | NO | — | Non-staff expenditure in GBP |
| `Cost_Behaviour` | `VARCHAR(50)` | NO | — | Cost behaviour classification |

### Patients

**Grain:** One synthetic patient.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Patient_ID` | `INT` | NO | PK | Synthetic primary key |
| `Birth_Year` | `SMALLINT` | NO | — | Year of birth, not a full DOB |
| `Sex` | `VARCHAR(20)` | NO | — | Recorded demographic category |
| `Registration_Date` | `DATE` | NO | — | Date first registered in synthetic trust |

### Service_Units

**Grain:** One operational service unit.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Unit_ID` | `INT` | NO | PK | Primary key |
| `Department_ID` | `SMALLINT` | NO | FK → Departments.Department_ID | Foreign key to Departments.Department_ID |
| `Unit_Name` | `NVARCHAR(50)` | NO | — | Human-readable operational unit name |
| `Unit_Type` | `NVARCHAR(50)` | NO | — | Inpatient / Outpatient / Emergency |
| `Active_Status` | `TINYINT` | NO | — | 1 active, 0 inactive |

### Staff

**Grain:** One synthetic staff member.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Staff_ID` | `INT` | NO | PK | Primary key |
| `Home_Unit_ID` | `INT` | NO | FK → Service_Units.Unit_ID | Foreign key to Service_Units.Unit_ID; primary assigned unit |
| `Staff_Role` | `VARCHAR(60)` | NO | — | Role description |
| `Staff_Grade` | `VARCHAR(30)` | NO | — | NHS-style band or medical grade |
| `Employment_Type` | `VARCHAR(30)` | NO | — | Permanent / Bank / Agency |
| `Hire_Date` | `DATE` | NO | — | Employment start |
| `End_Date` | `DATE` | YES | — | Optional employment end; blank means ongoing |
| `Base_Hourly_Rate` | `DECIMAL(10,2)` | NO | — | Synthetic GBP hourly rate; not an official pay scale |

### Staff_Shifts

**Grain:** One staff shift.

| Column | SQL Server type | Nullable | Key / relationship | Description |
|---|---|---|---|---|
| `Shift_ID` | `INT` | NO | PK | Staff shift identifier |
| `Staff_ID` | `INT` | NO | FK → Staff.Staff_ID | Synthetic staff identifier |
| `Unit_ID` | `INT` | NO | FK → Service_Units.Unit_ID | Service unit identifier |
| `Shift_Start` | `DATETIME2(7)` | NO | — | Shift start timestamp |
| `Shift_End` | `DATETIME2(7)` | NO | — | Shift end timestamp |
| `Shift_Type` | `VARCHAR(50)` | NO | — | Staffing shift category |
| `Paid_Hours` | `DECIMAL(6,2)` | NO | — | Paid shift hours |
| `Applied_Hourly_Rate` | `DECIMAL(10,2)` | NO | — | Applied hourly pay rate in GBP |
| `Shift_Cost` | `DECIMAL(12,2)` | NO | — | Total shift cost in GBP |

## Unique constraints

| Table | Columns |
|---|---|
| `Appointments` | `Slot_ID` |
| `Bed_Occupancy_Daily` | `Unit_ID`, `Report_Date` |
| `Department_Capacity_Daily` | `Unit_ID`, `Report_Date` |

## Foreign key enforcement

All 17 exported foreign keys are enabled and trusted, with NO ACTION on update and delete.

## Implementation notes

- `Discharge_Readiness.Admission_ID` is a foreign key but is not uniquely constrained in the exported schema.
- Business descriptions do not imply additional enforced constraints.
- This dictionary documents the schema, not a fresh validation of the underlying records.
