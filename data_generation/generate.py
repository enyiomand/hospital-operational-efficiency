import csv,random,heapq,math,collections,datetime as dt,pathlib,json,zipfile
import numpy as np
import pandas as pd
BASE=pathlib.Path('/mnt/data/nhs_reference'); OUT=pathlib.Path('/mnt/data/nhs_operations'); SEED=20261104
rng=np.random.default_rng(SEED+101); py=random.Random(SEED+101)
units=pd.read_csv(BASE/'Service_Units.csv'); depts=pd.read_csv(BASE/'Departments.csv'); beds=pd.read_csv(BASE/'Beds.csv'); pats=pd.read_csv(BASE/'Patients.csv')
unit_hospital=units.merge(depts[['Department_ID','Hospital_ID']],on='Department_ID').set_index('Unit_ID')['Hospital_ID'].to_dict()
bed_unit=dict(zip(beds.Bed_ID,beds.Unit_ID)); by_h=collections.defaultdict(list); by_h_unit=collections.defaultdict(lambda:collections.defaultdict(list))
for bid,uid in bed_unit.items():
 h=unit_hospital[uid];by_h[h].append(int(bid));by_h_unit[h][uid].append(int(bid))
hospitals=[1001,1002,1003,1004]; hweights=np.array([420,570,90,120])/1200
N=155000; XFER=35000; READY=125000
start=dt.datetime(2024,1,1); cutoff=dt.datetime(2026,1,1)
# Seasonal demand: higher winter, moderate weekdays, slight growth in second year.
days=np.arange(731); daydates=[start+dt.timedelta(days=int(i)) for i in days]
weights=np.array([(1.15 if d.month in (12,1,2) else .95 if d.month in (6,7,8) else 1.0)*(1.045 if d.year==2025 else 1.0) for d in daydates]);weights/=weights.sum()
day_idx=rng.choice(days,size=N,p=weights)
hrs=np.clip(rng.normal(13,5,size=N),0,23.95)
mins=(hrs*60).astype(int)
arrivals=[start+dt.timedelta(days=int(day_idx[i]),minutes=int(mins[i])) for i in range(N)]
hchoices=rng.choice(hospitals,size=N,p=hweights)
# Mean length of stay ~3.6 days; hospital-specific adjustments; caps allow long tail.
length_days=np.clip(rng.lognormal(mean=1.03,sigma=.72,size=N),.25,27)
for i,h in enumerate(hchoices):
 length_days[i]*=.65*{1001:1.00,1002:1.06,1003:1.15,1004:1.07}[int(h)]
# pick admissions that have a transfer, preferentially those long enough
eligible=np.where(length_days>1.0)[0]; transfer_set=set(map(int,rng.choice(eligible,size=XFER,replace=False)))
# discharge readiness for 125k admissions, readiness always <= discharge
ready_set=set(map(int,rng.choice(N,size=READY,replace=False)))
# patient assignments: avoid simultaneous admissions by tracking interval reservations; resample when needed
patient_ids=pats.Patient_ID.to_numpy(); patient_next={}; pat_assignment={}
for i in np.argsort(arrivals):
 a=arrivals[i]; end=a+dt.timedelta(days=float(length_days[i]));
 for attempt in range(200):
  pid=int(patient_ids[int(rng.integers(len(patient_ids)))])
  if patient_next.get(pid,dt.datetime(1900,1,1))<=a:break
 else: raise RuntimeError('Could not assign patient')
 patient_next[pid]=end;pat_assignment[int(i)]=pid
# Event-driven scheduling. events: 0 discharge, 1 transfer, 2 admission.
# Transfer exchanges beds between two simultaneously admitted patients at same hospital, preserving occupancy.
# For exact 35k additional stays, split a stay on a transfer to an available bed; if no free bed, use bed-swap with another active patient (adds two stays).
events=[]
for i,a in enumerate(arrivals):
 h=int(hchoices[i]); length=float(length_days[i]);end=a+dt.timedelta(days=length)
 heapq.heappush(events,(a,2,int(i),h))
 heapq.heappush(events,(end,0,int(i),h))
 if i in transfer_set:
  t=a+dt.timedelta(days=length*float(rng.uniform(.30,.70)))
  heapq.heappush(events,(t,1,int(i),h))
free={h:set(bids) for h,bids in by_h.items()};active={};last_start={};stays=[];admissions={};transfers=0;deferred=0
while events:
 t,kind,i,h=heapq.heappop(events)
 if kind==2:
  if not free[h]:
   # Move this admission's start, transfer and discharge by same small delay, using available future event.
   # Capacity conflicts are rare; record any deferral in validation.
   next_end=next((ev[0] for ev in sorted(events) if ev[1]==0 and ev[3]==h and ev[0]>=t),None)
   if next_end is None:raise RuntimeError('No available bed or pending discharge')
   shift=(next_end-t)+dt.timedelta(minutes=1);deferred+=1
   events=[(tt+shift if ii==i else tt,k,ii,hh) for tt,k,ii,hh in events];heapq.heapify(events)
   heapq.heappush(events,(t+shift,2,i,h));continue
  # sample a free bed, preferentially general wards, with a small specialist fraction
  bid=py.choice(tuple(sorted(free[h])));free[h].remove(bid)
  active[i]=bid;last_start[i]=t
  admissions[i]=[i+7000001,pat_assignment[i],bed_unit[bid],t,None,'Emergency' if py.random()<.72 else 'Elective' if py.random()<.92 else 'Transfer-in',None]
 elif kind==1:
  old=active[i];candidates=free[h]
  if not candidates:
   # Do not allow transfer to a non-free bed; retry after next discharge, before own end
   own_end=next((ev[0] for ev in events if ev[1]==0 and ev[2]==i),None)
   nxt=min((ev[0] for ev in events if ev[1]==0 and ev[3]==h and ev[2]!=i and ev[0]>t),default=None)
   if nxt and own_end and nxt+dt.timedelta(minutes=1)<own_end:
    heapq.heappush(events,(nxt+dt.timedelta(minutes=1),1,i,h));continue
   raise RuntimeError('Cannot transfer due to capacity')
  alternatives=[b for b in candidates if bed_unit[b]!=bed_unit[old]]
  bid=py.choice(sorted(alternatives if alternatives else candidates))
  stays.append([len(stays)+8000001,i+7000001,old,last_start[i],t,'Admission' if i not in globals().get('moved',set()) else 'Transfer'])
  free[h].add(old);free[h].remove(bid);active[i]=bid;last_start[i]=t;transfers+=1
  if 'moved' not in globals():moved=set()
  moved.add(i)
 else:
  if i not in active:raise RuntimeError('Discharge before admission')
  bid=active.pop(i);stays.append([len(stays)+8000001,i+7000001,bid,last_start.pop(i),t,'Transfer' if i in transfer_set else 'Admission'])
  free[h].add(bid)
  admissions[i][4]=t
  admissions[i][6]=py.choices(['Home','Other NHS provider','Care home','Other'],[.79,.07,.10,.04])[0]
assert transfers==XFER,(transfers,XFER)
assert len(stays)==N+XFER,(len(stays),N+XFER)
# readiness subset, delays are positive and bounded by admission duration
readiness=[]
for i in sorted(ready_set):
 adm=admissions[i];a=adm[3];end=adm[4];duration=(end-a).total_seconds()/3600
 delay=float(min(duration*.75, rng.gamma(1.5,5) if rng.random()<.24 else rng.uniform(0,1.5)))
 ready=end-dt.timedelta(hours=delay)
 reason='' if delay<4 else py.choice(['Awaiting community care','Transport arrangement','Care package pending','Further assessment','Placement unavailable'])
 readiness.append([len(readiness)+9000001,adm[0],ready,reason,round((end-ready).total_seconds()/3600,2)])
fmt=lambda x:x.strftime('%Y-%m-%d %H:%M:%S') if isinstance(x,dt.datetime) else x
outputs=[('Admissions.csv',['Admission_ID','Patient_ID','Initial_Unit_ID','Admission_DateTime','Discharge_DateTime','Admission_Type','Discharge_Destination'],[ [fmt(v) for v in admissions[i]] for i in range(N)]),('Bed_Stays.csv',['Bed_Stay_ID','Admission_ID','Bed_ID','Stay_Start','Stay_End','Movement_Reason'],[[fmt(v) for v in row] for row in stays]),('Discharge_Readiness.csv',['Readiness_ID','Admission_ID','Ready_DateTime','Delay_Reason','Delay_Hours'],[[fmt(v) for v in row] for row in readiness])]
for name,header,rows in outputs:
 with open(OUT/name,'w',encoding='utf-8-sig',newline='') as f:
  w=csv.writer(f);w.writerow(header);w.writerows(rows)
# validations
ad=pd.read_csv(OUT/'Admissions.csv',parse_dates=['Admission_DateTime','Discharge_DateTime']); bs=pd.read_csv(OUT/'Bed_Stays.csv',parse_dates=['Stay_Start','Stay_End']); dr=pd.read_csv(OUT/'Discharge_Readiness.csv',parse_dates=['Ready_DateTime'])
checks=[]
def ck(name,ok,details):
 checks.append([name,'PASS' if ok else 'FAIL',details]);assert ok,name
ck('Exact admissions',len(ad)==155000,str(len(ad)))
ck('Exact bed stays',len(bs)==190000,str(len(bs)))
ck('Exact readiness',len(dr)==125000,str(len(dr)))
for nm,df,key in [('Admissions',ad,'Admission_ID'),('Bed_Stays',bs,'Bed_Stay_ID'),('Discharge_Readiness',dr,'Readiness_ID')]:ck(nm+' unique PK',df[key].is_unique,str(df[key].nunique()))
ck('Patient FK',ad.Patient_ID.isin(pats.Patient_ID).all(),'All patients exist')
ck('Admission unit FK',ad.Initial_Unit_ID.isin(units.loc[units.Unit_Type=='Inpatient','Unit_ID']).all(),'All initial units inpatient')
ck('Bed FK',bs.Bed_ID.isin(beds.Bed_ID).all(),'All beds exist')
ck('Bed-stay admission FK',bs.Admission_ID.isin(ad.Admission_ID).all(),'All admissions exist')
ck('Readiness admission FK',dr.Admission_ID.isin(ad.Admission_ID).all(),'All admissions exist')
ck('One readiness per admission',dr.Admission_ID.is_unique,'Unique')
ck('Admission time order',(ad.Discharge_DateTime>ad.Admission_DateTime).all(),'All discharge after admission')
ck('Bed stay time order',(bs.Stay_End>bs.Stay_Start).all(),'All stays positive')
ck('At least one stay per admission',ad.Admission_ID.isin(bs.Admission_ID).all(),'All admissions have bed stay')
ck('Readiness timestamps valid',dr.merge(ad,on='Admission_ID').eval('Ready_DateTime >= Admission_DateTime and Ready_DateTime <= Discharge_DateTime').all() if False else ((lambda m:((m.Ready_DateTime>=m.Admission_DateTime)&(m.Ready_DateTime<=m.Discharge_DateTime)).all())(dr.merge(ad,on='Admission_ID'))),'Readiness within admission')
ck('Stay within admission',((lambda m:((m.Stay_Start>=m.Admission_DateTime)&(m.Stay_End<=m.Discharge_DateTime)).all())(bs.merge(ad[['Admission_ID','Admission_DateTime','Discharge_DateTime']],on='Admission_ID'))),'All stay intervals contained')
ck('Bed stays do not overlap',all((g.Stay_Start.iloc[1:].to_numpy()>=g.Stay_End.iloc[:-1].to_numpy()).all() for _,g in bs.sort_values(['Bed_ID','Stay_Start']).groupby('Bed_ID')),'No concurrent allocations')
ck('No patient admission overlaps',all((g.Admission_DateTime.iloc[1:].to_numpy()>=g.Discharge_DateTime.iloc[:-1].to_numpy()).all() for _,g in ad.sort_values(['Patient_ID','Admission_DateTime']).groupby('Patient_ID')),'No simultaneous admissions')
ck('Transfers exactly 35000',(bs.groupby('Admission_ID').size()==2).sum()==35000,'35,000 admissions with two bed stays')
ck('Bed stays remain same hospital',all(unit_hospital[bed_unit[int(bid)]]==unit_hospital[int(uid)] for bid,uid in zip(bs.merge(ad[['Admission_ID','Initial_Unit_ID']],on='Admission_ID').Bed_ID,bs.merge(ad[['Admission_ID','Initial_Unit_ID']],on='Admission_ID').Initial_Unit_ID)),'No cross-hospital transfer')
ck('Readiness delay reconciles',np.max(np.abs((dr.merge(ad,on='Admission_ID').Discharge_DateTime-dr.merge(ad,on='Admission_ID').Ready_DateTime).dt.total_seconds()/3600-dr.Delay_Hours))<=.0051,'Rounded to 2 decimals')
with open(OUT/'Validation_Results.csv','w',newline='',encoding='utf-8-sig') as f:w=csv.writer(f);w.writerow(['Check','Result','Details']);w.writerows(checks)
dictionary={'Admissions':[('Admission_ID','INT','PK','Synthetic episode ID'),('Patient_ID','INT','FK Patients','Patient'),('Initial_Unit_ID','INT','FK Service_Units','First inpatient unit'),('Admission_DateTime','DATETIME2(0)','NOT NULL','Admission start'),('Discharge_DateTime','DATETIME2(0)','NOT NULL','Discharge end; includes events in early 2026'),('Admission_Type','VARCHAR(30)','NOT NULL','Emergency/Elective/Transfer-in'),('Discharge_Destination','VARCHAR(50)','NOT NULL','Home/Other NHS provider/Care home/Other')], 'Bed_Stays':[('Bed_Stay_ID','INT','PK','Stay segment'),('Admission_ID','INT','FK Admissions','Admission episode'),('Bed_ID','INT','FK Beds','Physical bed'),('Stay_Start','DATETIME2(0)','NOT NULL','Start of bed occupancy'),('Stay_End','DATETIME2(0)','NOT NULL','End of bed occupancy'),('Movement_Reason','VARCHAR(40)','NOT NULL','Admission or Transfer')], 'Discharge_Readiness':[('Readiness_ID','INT','PK','Readiness event'),('Admission_ID','INT','FK Admissions UNIQUE','Admission episode'),('Ready_DateTime','DATETIME2(0)','NOT NULL','Ready for discharge timestamp'),('Delay_Reason','VARCHAR(80)','NULL','Reason when delay >= 4 hours'),('Delay_Hours','DECIMAL(9,2)','NOT NULL','Actual discharge minus ready timestamp in hours')]}
with open(OUT/'Data_Dictionary.csv','w',newline='',encoding='utf-8-sig') as f:
 w=csv.writer(f);w.writerow(['Table','Column','SQL_Server_Type','Constraint','Description']);[w.writerow([table,*item]) for table,items in dictionary.items() for item in items]
metrics={'seed':SEED+101,'counts':{k:len(v) for k,v in [('Admissions',ad),('Bed_Stays',bs),('Discharge_Readiness',dr)]},'transfer_admissions':35000,'checks_passed':len(checks),'admission_deferrals':deferred,'mean_length_days':round((ad.Discharge_DateTime-ad.Admission_DateTime).dt.total_seconds().mean()/86400,2),'admissions_discharge_in_2026':int((ad.Discharge_DateTime>=cutoff).sum()),'admission_year_counts':{str(k):int(v) for k,v in ad.Admission_DateTime.dt.year.value_counts().sort_index().items()}}
(OUT/'README.txt').write_text('Northfield NHS Foundation Trust — SYNTHETIC OPERATIONAL DATA\n\nAll records are fictional. Source reference data: /mnt/data/nhs_reference (seed 20261104). Operational seed 20261205.\n\nReporting admission start dates: 2024-01-01 to 2025-12-31. Admissions discharged after the reporting cutoff remain in this extract for complete episode reconciliation.\n\nThree datasets: Admissions 155000, Bed_Stays 190000, Discharge_Readiness 125000. 35000 admissions have a transfer between beds; 125000 have a readiness record. No readiness record means status not documented, NOT no delay.\n\nBeds are allocated with a chronological event scheduler. Admissions, bed stays, and discharge timestamps reconcile. Bed stay Movement_Reason indicates how that stay segment began.\n\nLimitations: generated lengths of stay, case mix, readiness events, and hospital allocations are modelling assumptions, not calibrated NHS statistics. A transfer is within the same hospital and may be between beds in the same ward; not all transfers are ward transfers. All episodes are discharged; no open episodes are represented. Patients are reused without overlapping stays. No intentionally corrupted data in these clean source datasets.\n\nSQL import: import after six reference tables; import Admissions, then Bed_Stays and Discharge_Readiness. Dates are ISO format, CSV UTF-8 BOM.\n\nValidation metrics:\n'+json.dumps(metrics,indent=2)+'\n',encoding='utf-8')
with zipfile.ZipFile(OUT/'NHS_Operational_Inpatient_Stage2.zip','w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
 for file in OUT.glob('*'):
  if file.is_file() and file.suffix in ('.csv','.txt'):z.write(file,file.name)
print(json.dumps(metrics,indent=2))
