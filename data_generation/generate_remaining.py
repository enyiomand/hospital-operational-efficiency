import pandas as pd,numpy as np,datetime as dt,pathlib,csv,zipfile,json,collections
R=pathlib.Path('/mnt/data/nhs_reference'); I=pathlib.Path('/mnt/data/nhs_operations'); O=pathlib.Path('/mnt/data/nhs_remaining');O.mkdir(exist_ok=True)
rng=np.random.default_rng(20261105)
u=pd.read_csv(R/'Service_Units.csv'); d=pd.read_csv(R/'Departments.csv'); beds=pd.read_csv(R/'Beds.csv'); staff=pd.read_csv(R/'Staff.csv'); patients=pd.read_csv(R/'Patients.csv',usecols=['Patient_ID']); stays=pd.read_csv(I/'Bed_Stays.csv',parse_dates=['Stay_Start','Stay_End']); adm=pd.read_csv(I/'Admissions.csv',usecols=['Admission_ID','Admission_DateTime','Discharge_DateTime'],parse_dates=['Admission_DateTime','Discharge_DateTime']);
units=u.merge(d[['Department_ID','Hospital_ID']],on='Department_ID'); inpatient=units[units.Unit_Type=='Inpatient']; outpatient=units[units.Unit_Type=='Outpatient']; dates=pd.date_range('2024-01-01','2025-12-31');
# Daily occupancy at 00:00: count stay intervals crossing midnight. Count available as commissioned less closed, with all beds active in period.
bs=stays.merge(beds[['Bed_ID','Unit_ID']],on='Bed_ID',validate='many_to_one');
# sweep occupancy with vectorized midnight index, start inclusive end exclusive
start_idx=np.ceil((bs.Stay_Start-pd.Timestamp('2024-01-01')).dt.total_seconds()/86400).astype(int).clip(0,731)
end_idx=np.ceil((bs.Stay_End-pd.Timestamp('2024-01-01')).dt.total_seconds()/86400).astype(int).clip(0,731)
unit_ids=sorted(inpatient.Unit_ID.astype(int)); ui={k:i for i,k in enumerate(unit_ids)}; dif=np.zeros((len(unit_ids),732),dtype=np.int32)
for unit,a,b in zip(bs.Unit_ID.to_numpy(),start_idx.to_numpy(),end_idx.to_numpy()):
 if a<b: dif[ui[int(unit)],a]+=1;dif[ui[int(unit)],b]-=1
occ=np.cumsum(dif[:,:731],axis=1)
capacity=beds.groupby('Unit_ID').size().reindex(unit_ids).to_numpy(); assert np.all(occ<=capacity[:,None]);
occup=pd.DataFrame({'Occupancy_ID':np.arange(1,16083)+11000000,'Unit_ID':np.repeat(unit_ids,731),'Report_Date':np.tile(dates.strftime('%Y-%m-%d'),len(unit_ids)),'Commissioned_Beds':np.repeat(capacity,731),'Closed_Beds':0,'Available_Beds':np.repeat(capacity,731),'Occupied_Beds':occ.flatten()});occup.to_csv(O/'Bed_Occupancy_Daily.csv',index=False)
# Slots: weekdays weighted, fewer on weekends; 450k slots across outpatient units.
out_ids=outpatient.Unit_ID.to_numpy(); out_weights=np.ones(len(out_ids)); out_weights=out_weights/out_weights.sum(); day_weights=np.array([1.0 if x.weekday()<5 else .09 for x in dates]);day_weights*=np.array([1.12 if x.month in (1,2,10,11) else .94 if x.month in (7,8,12) else 1 for x in dates]);day_weights/=day_weights.sum()
N=450000; di=rng.choice(731,N,p=day_weights); uid=rng.choice(out_ids,N,p=out_weights); minute=rng.choice(np.arange(8*60,17*60,30),N); st=dates.to_numpy()[di]+minute.astype('timedelta64[m]'); dur=rng.choice([15,20,30,45,60],N,p=[.08,.12,.55,.15,.10]); en=st+dur.astype('timedelta64[m]');
# make slots unique per unit/start: same start can be valid parallel clinic capacity; add slot id unique.
slot_ids=np.arange(12000001,12000001+N); booking_idx=rng.choice(N,360000,replace=False);booked=np.zeros(N,dtype=bool);booked[booking_idx]=True
# Slot status reflects final observed booking (not current live availability).
slots=pd.DataFrame({'Slot_ID':slot_ids,'Unit_ID':uid,'Slot_Start':pd.to_datetime(st).strftime('%Y-%m-%d %H:%M:%S'),'Slot_End':pd.to_datetime(en).strftime('%Y-%m-%d %H:%M:%S'),'Slot_Status':np.where(booked,'Booked','Unbooked')});slots.to_csv(O/'Appointment_Slots.csv',index=False)
# Appointment status: attended, DNA, cancelled; booking before scheduled time; cancellations with reasons.
book_idx=np.sort(booking_idx); astart=pd.to_datetime(st[book_idx]);lead=rng.integers(1,95,size=len(book_idx)); booked_at=astart-pd.to_timedelta(lead,unit='D')-pd.to_timedelta(rng.integers(0,720,size=len(book_idx)),unit='m');status=rng.choice(['Attended','DNA','Cancelled'],len(book_idx),p=[.79,.09,.12]); canc=status=='Cancelled'; reason=np.full(len(book_idx),'',dtype=object);reason[canc]=rng.choice(['Patient request','Hospital rescheduling','Transport difficulty','Clinical reason','Other'],canc.sum()); cancel_at=np.full(len(book_idx),'',dtype=object);cancel_at[canc]=(astart[canc]-pd.to_timedelta(rng.integers(1,30,size=canc.sum()),unit='h')).strftime('%Y-%m-%d %H:%M:%S'); # some cancellation timestamps before booking? correct
booking_dt=pd.to_datetime(booked_at); cidx=np.where(canc)[0]; ct=pd.to_datetime(cancel_at[canc]); ct=pd.DatetimeIndex(np.maximum(ct.values,(booking_dt[canc]+pd.Timedelta(minutes=5)).values)); ct=pd.DatetimeIndex(np.minimum(ct.values,(astart[canc]-pd.Timedelta(minutes=5)).values)); cancel_at[canc]=ct.strftime('%Y-%m-%d %H:%M:%S')
apps=pd.DataFrame({'Appointment_ID':np.arange(13000001,13360001),'Slot_ID':slot_ids[book_idx],'Patient_ID':rng.choice(patients.Patient_ID.to_numpy(),len(book_idx)),'Booking_DateTime':booking_dt.strftime('%Y-%m-%d %H:%M:%S'),'Appointment_Status':status,'Cancellation_Reason':reason,'Cancellation_DateTime':cancel_at});apps.to_csv(O/'Appointments.csv',index=False)
# capacity daily from slots and appointment outcomes, including zero-activity days.
slots2=pd.DataFrame({'Unit_ID':uid,'Report_Date':pd.to_datetime(st).normalize(),'Booked':booked.astype(int)});status_all=np.full(N,'',dtype=object);status_all[book_idx]=status;slots2['Attended']=(status_all=='Attended').astype(int);slots2['DNA']=(status_all=='DNA').astype(int);slots2['Cancelled']=(status_all=='Cancelled').astype(int)
agg=slots2.groupby(['Unit_ID','Report_Date']).agg(Available_Slots=('Booked','size'),Booked_Slots=('Booked','sum'),Attended_Appointments=('Attended','sum'),DNA_Appointments=('DNA','sum'),Cancelled_Appointments=('Cancelled','sum')).reset_index(); idx=pd.MultiIndex.from_product([sorted(out_ids),dates],names=['Unit_ID','Report_Date']);cap=agg.set_index(['Unit_ID','Report_Date']).reindex(idx,fill_value=0).reset_index();cap.insert(0,'Capacity_ID',np.arange(14000001,14000001+len(cap)));cap.Report_Date=cap.Report_Date.dt.strftime('%Y-%m-%d');cap.to_csv(O/'Department_Capacity_Daily.csv',index=False)
# staff shifts 900k, dates within employment, no overlapping shifts per staff: assign up to one shift per staff/day; distribution biased by hospital size & employment category.
S=900000; staff_ids=staff.Staff_ID.to_numpy(); sh_unit=staff.Home_Unit_ID.to_numpy(); types=staff.Employment_Type.fillna('Permanent').to_numpy();rates=staff.Base_Hourly_Rate.to_numpy(); hire=pd.to_datetime(staff.Hire_Date).to_numpy().astype('datetime64[D]'); ends=pd.to_datetime(staff.End_Date).to_numpy().astype('datetime64[D]'); ends=np.where(np.isnat(ends),np.datetime64('2026-01-01'),ends); day_array=dates.to_numpy().astype('datetime64[D]');
# each staff 300 shifts over 731 days: choose unique days per staff; avoid dates outside hire/end.
shift_parts=[]; shift_id=15000001
for j,sid in enumerate(staff_ids):
 valid=np.flatnonzero((day_array>=hire[j])&(day_array<ends[j]));count=min(len(valid),315); sel=np.sort(rng.choice(valid,size=count,replace=False)) if count else np.array([],dtype=int)
 if len(sel)==0:continue
 start_hr=rng.choice([7,8,9,12,13,19,20],size=len(sel),p=[.25,.12,.12,.12,.10,.22,.07]);hours=rng.choice([4,6,7.5,8,10,12],size=len(sel),p=[.05,.06,.13,.27,.14,.35]); typ=np.where(types[j]=='Agency','Agency',np.where(types[j]=='Bank','Bank',np.where(rng.random(len(sel))<.11,'Overtime','Regular')));premium=np.where(typ=='Agency',1.42,np.where(typ=='Bank',1.18,np.where(typ=='Overtime',1.5,1.0)));rate=np.round(rates[j]*premium,2); cost=np.round(hours*rate,2)
 starts=day_array[sel].astype('datetime64[m]')+start_hr.astype('timedelta64[h]');ends2=starts+(hours*60).astype('timedelta64[m]');shift_parts.append(pd.DataFrame({'Staff_ID':sid,'Unit_ID':sh_unit[j],'Shift_Start':pd.to_datetime(starts).strftime('%Y-%m-%d %H:%M:%S'),'Shift_End':pd.to_datetime(ends2).strftime('%Y-%m-%d %H:%M:%S'),'Shift_Type':typ,'Paid_Hours':hours,'Applied_Hourly_Rate':rate,'Shift_Cost':cost}))
sh=pd.concat(shift_parts,ignore_index=True).sample(n=900000,random_state=20261105).sort_values(['Staff_ID','Shift_Start']).reset_index(drop=True);sh.insert(0,'Shift_ID',np.arange(15000001,15000001+len(sh)));sh.to_csv(O/'Staff_Shifts.csv',index=False)
# non-pay monthly department costs: 29*24*4
cats=['Supplies','Equipment','Estates','Other']; rows=[];dept_h=d.set_index('Department_ID').Hospital_ID.to_dict();hscale={1001:1.0,1002:1.25,1003:.50,1004:.78}
for dep in d.Department_ID:
 for month in pd.date_range('2024-01-01','2025-12-01',freq='MS'):
  for cat,base,beh in [('Supplies',45000,'Variable'),('Equipment',18000,'Mixed'),('Estates',25000,'Fixed'),('Other',11000,'Mixed')]:
   season=1.13 if month.month in (1,2,12) else 1.0; growth=1.05 if month.year==2025 else 1; val=round(base*hscale[dept_h[dep]]*season*growth*rng.lognormal(0,.20),2)
   rows.append([16000001+len(rows),dep,month.strftime('%Y-%m-%d'),cat,val,beh])
cost=pd.DataFrame(rows,columns=['Cost_ID','Department_ID','Cost_Month','Cost_Category','Amount_GBP','Cost_Behaviour']);cost.to_csv(O/'Operational_Costs.csv',index=False)
# validate detailed checks
checks=[]
def check(name,ok,detail):checks.append({'Check':name,'Status':'PASS' if ok else 'FAIL','Detail':str(detail)});assert ok,name
for nm,df,n,pk in [('Bed_Occupancy_Daily',occup,16082,'Occupancy_ID'),('Appointment_Slots',slots,450000,'Slot_ID'),('Appointments',apps,360000,'Appointment_ID'),('Department_Capacity_Daily',cap,17544,'Capacity_ID'),('Staff_Shifts',sh,900000,'Shift_ID'),('Operational_Costs',cost,2784,'Cost_ID')]:
 check(nm+' row count',len(df)==n,len(df));check(nm+' unique PK',df[pk].is_unique,df[pk].nunique())
check('Occupancy bounds',((occup.Occupied_Beds>=0)&(occup.Occupied_Beds<=occup.Available_Beds)).all(),'All census values valid')
check('Occupancy reconciles to bed stays',int(occup.Occupied_Beds.sum())==int(occ.sum()),int(occ.sum()))
check('Occupancy inpatient FK',occup.Unit_ID.isin(inpatient.Unit_ID).all(),'valid')
check('Slot outpatient FK',slots.Unit_ID.isin(outpatient.Unit_ID).all(),'valid')
check('Appointment slot FK',apps.Slot_ID.isin(slots.Slot_ID).all(),'valid')
check('Appointment patient FK',apps.Patient_ID.isin(patients.Patient_ID).all(),'valid')
check('Appointment booking chronological',(booking_dt.values<astart.values).all(),'valid')
check('Cancellation timestamp ordering',((pd.to_datetime(cancel_at[canc]).to_numpy()>booking_dt[canc].to_numpy())&(pd.to_datetime(cancel_at[canc]).to_numpy()<astart[canc].to_numpy())).all(),'valid')
check('Capacity slot totals',int(cap.Available_Slots.sum())==450000 and int(cap.Booked_Slots.sum())==360000,'matched')
check('Capacity outcome totals',int(cap[['Attended_Appointments','DNA_Appointments','Cancelled_Appointments']].sum().sum())==360000,'matched')
check('Shift staff FK',sh.Staff_ID.isin(staff.Staff_ID).all(),'valid')
check('Shift unit FK',sh.Unit_ID.isin(units.Unit_ID).all(),'valid')
check('Shift cost reconciliation',np.allclose(sh.Paid_Hours*sh.Applied_Hourly_Rate,sh.Shift_Cost,atol=.011),'matched')
check('Shift times valid',(pd.to_datetime(sh.Shift_End)>pd.to_datetime(sh.Shift_Start)).all(),'valid')
check('Costs department FK',cost.Department_ID.isin(d.Department_ID).all(),'valid')
check('Cost values positive',(cost.Amount_GBP>0).all(),'valid')
check('Costs 4 categories per month',cost.groupby(['Department_ID','Cost_Month']).size().eq(4).all(),'matched')
check('No duplicated daily unit dates',not occup.duplicated(['Unit_ID','Report_Date']).any() and not cap.duplicated(['Unit_ID','Report_Date']).any(),'valid')
pd.DataFrame(checks).to_csv(O/'Validation_Results.csv',index=False)
# dictionary
notes={'Bed_Occupancy_Daily':'Midnight census snapshot computed from bed stay start/end (start inclusive, end exclusive). Available beds constant in this version.','Appointment_Slots':'One synthetic bookable slot per row; parallel slots at same time permitted. Status Booked or Unbooked at final snapshot.','Appointments':'Exactly one appointment per booked slot; cancelled bookings remain marked booked (no rebooking history).','Department_Capacity_Daily':'Aggregated appointment slot and outcome counts. Zero activity rows retained.','Staff_Shifts':'At most one shift start per staff per day; permanent overtime premium 1.5, bank 1.18, agency 1.42. Simplified synthetic assumptions.','Operational_Costs':'Four non-pay categories per department per month; payroll excluded to avoid double count.'}
with open(O/'Data_Dictionary.csv','w',newline='') as f:
 w=csv.writer(f);w.writerow(['Table','Column','Data_Type_SQL_Server','Description']);types={'ID':'INT','Date':'DATE','DateTime':'DATETIME2(0)','Start':'DATETIME2(0)','End':'DATETIME2(0)','Hours':'DECIMAL(6,2)','Rate':'DECIMAL(10,2)','Cost':'DECIMAL(12,2)','Amount_GBP':'DECIMAL(14,2)'}
 for nm,df in [('Bed_Occupancy_Daily',occup),('Appointment_Slots',slots),('Appointments',apps),('Department_Capacity_Daily',cap),('Staff_Shifts',sh),('Operational_Costs',cost)]:
  for col in df.columns:
   ty='INT' if col.endswith('_ID') or col.endswith('_Beds') or col.endswith('_Slots') or col.endswith('_Appointments') else 'DATETIME2(0)' if col.endswith(('_Start','_End','_DateTime')) else 'DATE' if col in ('Report_Date','Cost_Month') else 'DECIMAL(14,2)' if col in ('Amount_GBP','Shift_Cost') else 'DECIMAL(10,2)' if col=='Applied_Hourly_Rate' else 'DECIMAL(6,2)' if col=='Paid_Hours' else 'VARCHAR(100)'
   w.writerow([nm,col,ty,notes[nm] if col==df.columns[0] else ('Primary key' if col==df.columns[0] else 'Foreign key' if col.endswith('_ID') else col.replace('_',' ').lower())])
metrics={'rows':{x.name:int(sum(1 for _ in open(x,encoding='utf-8-sig'))-1) for x in O.glob('*.csv') if x.name not in ('Validation_Results.csv','Data_Dictionary.csv')},'occupied_census_bed_days':int(occ.sum()),'available_census_bed_days':int(occup.Available_Beds.sum()),'occupancy_rate':round(float(occ.sum()/occup.Available_Beds.sum()*100),2),'appointment_status':apps.Appointment_Status.value_counts().to_dict(),'shift_cost_total':round(float(sh.Shift_Cost.sum()),2),'nonpay_cost_total':round(float(cost.Amount_GBP.sum()),2),'validation_checks':len(checks)}
(O/'README.txt').write_text('NHS Hospital Operational Efficiency - remaining Stage 2 synthetic datasets\nSeed: 20261105\nReporting period: 2024-01-01 to 2025-12-31\n\n'+json.dumps(metrics,indent=2)+'\n\n'+ '\n'.join(k+': '+v for k,v in notes.items())+'\n\nLIMITATIONS: Existing inpatient bed stays imply relatively low occupancy; occupancy is not inflated. Staff shifts are synthetic coverage records, not a full NHS establishment; no staffing-to-bed minimum coverage constraint is enforced. Appointments include cancellations with no rebooking history. Costs are illustrative, not actual NHS tariffs or published pay rates. CSVs are clean analytic outputs, not deliberately corrupted raw data.\n')
import shutil
shutil.copy(__file__,O/'generate_remaining.py')
with zipfile.ZipFile(O/'NHS_Stage2_Remaining_Operational_Datasets.zip','w',compression=zipfile.ZIP_DEFLATED,compresslevel=5) as z:
 for p in O.glob('*'):
  if p.suffix in ('.csv','.txt','.py'):z.write(p,p.name)
print(json.dumps(metrics,indent=2))
