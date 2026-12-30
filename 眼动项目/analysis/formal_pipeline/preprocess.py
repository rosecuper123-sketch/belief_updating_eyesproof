"""Formal V3.x data contract. Python 3.10+. No acquisition edits.
All analysis timestamps are half-open ms intervals in Host clock.
"""
import argparse, hashlib, json, math, re, shutil, subprocess, tempfile, warnings
from pathlib import Path
from collections import Counter, defaultdict
import numpy as np
import pandas as pd
from scipy.io import loadmat

HERE=Path(__file__).resolve().parent
KEY=['subject','trial_id']
NAMES=['nores1','haveres1','nores2','haveres2']
SCHEMA='formal-1.0'

def arr(x): return np.asarray(x).reshape(-1)
def recs(x): return [x] if isinstance(x,dict) else list(arr(x))
def num(x):
    try: return float(x)
    except (TypeError,ValueError): return np.nan
def subject_id(s):
    m=re.fullmatch(r'[Ss]?(\d+)',str(s).strip())
    if not m: raise ValueError(f'Invalid subject: {s}')
    return f'S{int(m[1]):02d}'
def readmat(p): return loadmat(p,simplify_cells=True)
def require(ok,msg):
    if not ok: raise ValueError(msg)
def sha(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''): h.update(chunk)
    return h.hexdigest()
def runs(mask):
    edge=np.flatnonzero(np.diff(np.r_[False,mask,False]))
    return zip(edge[::2],edge[1::2])
def csvwrite(df,p):
    df.to_csv(p,index=False,encoding='utf-8-sig')
def loadconfig(p):
    c=json.loads(Path(p).read_text())
    require(c['counts']==[10,40,10,80],'Only formal 10/40/10/80 supported')
    require(c['expected_hz']==1000,'Formal contract is 1000 Hz')
    require(len(c['prior'])==len(c['actual'])==2 and all(0<x<1 for x in c['prior']+c['actual']),'Bad probabilities')
    return c

def behavior(session,subject,c,decision):
    p=session if session.is_file() else session/'behavior.mat'
    session=session.parent if session.is_file() else session
    fallback=not p.exists()
    d=readmat(p) if not fallback else readmat(session/'plan.mat')
    plan=d['plan']; n=c['counts']; starts=np.cumsum([1,*n[:-1]])
    require(plan['version']==3 and subject_id(plan['subject'])==subject,'MAT version/subject mismatch')
    require(str(plan.get('acquisitionVersion','')) in ('3.3','3.3.1','3.4','3.4.1'),'Unknown formal acquisition version')
    require(not bool(plan.get('simulated',True)),'Simulated/unknown acquisition')
    if (session/'debug_config.mat').exists():
        require(readmat(session/'debug_config.mat')['cfg']['profile']=='formal','Debug acquisition excluded')
    require(np.array_equal(arr(plan['counts']),n) and np.array_equal(arr(plan['starts']),starts),'Plan size/start mismatch')
    require(plan['outcomeSeed']!=plan['timingSeed'],'Identical plan seeds')
    win=arr(plan['win']); require(len(win)==140,'Plan win length')
    iti,expect=arr(plan['iti']),arr(plan['expect'])
    require(len(iti)==len(expect)==140 and np.all((iti>=1)&(iti<=1.5)),'Bad planned timing')
    est=d.get('estimation',{}); rows=[]; logs={}; mouse={}
    if 'mouseTrials' in d:
        for x in recs(d['mouseTrials']):
            if isinstance(x,dict) and 'trial' in x:
                tid=int(x['trial']); require(tid not in mouse,'Duplicate mouseTrials entry'); mouse[tid]=x
    for b,(start,count,name) in enumerate(zip(starts,n,NAMES),1):
        r=(b-1)//2; w=win[start-1:start-1+count]; ex=expect[start-1:start-1+count]
        if b%2==0:
            require(np.isin(w,[0,1]).all() and np.all(w.reshape(-1,20).sum(1)==20*c['actual'][r]),f'B{b} planned quota mismatch')
            require(np.all((ex>=.8)&(ex<=1.2)),f'B{b} expectancy plan mismatch')
        else:
            require(np.isnan(w).all() and np.isnan(ex).all(),f'B{b} unexpected planned feedback')
        if fallback:
            chk=session/f'{subject}_B{b}.mat'
            if not chk.exists(): chk=session/f'S{int(subject[1:])}_B{b}.mat'
            z=readmat(chk) if chk.exists() else {}
            vals=z.get('haveres' if b%2==0 else 'nores',np.empty((0,4 if b%2==0 else 2)))
            lg=recs(z.get('trialLog',[]))
        else:
            vals=d.get(name,np.empty((0,4 if b%2==0 else 2))); lg=recs(d.get(f'log{b}',[]))
        vals=np.asarray(vals,float).reshape(-1,4 if b%2==0 else 2)
        require(len(vals)<=count,f'B{b} oversized behavior matrix')
        total=100
        for i in range(count):
            tid=int(start+i); x=vals[i] if i<len(vals) else np.full(vals.shape[1],np.nan)
            log=lg[i] if i<len(lg) and isinstance(lg[i],dict) else {}
            logs[tid]=log
            # A feedback-stage checkpoint before ITI is not a confirmed completed trial.
            valid=bool(x[0] in (0,1) and np.isfinite(x[1]) and x[1]>0 and log.get('id')==tid and
                       np.isfinite(num(log.get('itiEnd'))) and np.isfinite(num(log.get('response'))) and
                       abs(num(log.get('response'))-num(log.get('stimulus'))-x[1])<.005)
            reason='' if valid else 'missing_or_incomplete_behavior'
            if valid and b%2==0 and (x[2]!=w[i] or x[3]!=x[0]*(2*w[i]-1)):
                valid=False; reason='plan_outcome_score_mismatch'
            if valid and b%2==0: total+=x[3]
            point=num(est.get(f'point{2*r+1}'))/100
            rows.append(dict(subject=subject,trial_id=tid,block_index=b,trial_in_block=i+1,round=r+1,
                             feedback=b%2==0,phase=['pre1','feedback1','pre2','feedback2'][b-1],
                             prior=c['prior'][r],actual=c['actual'][r],p0=point,
                             choice=x[0] if valid else np.nan,rt_sec=x[1] if valid else np.nan,
                             reward=x[2] if valid and b%2==0 else np.nan,score=x[3] if valid and b%2==0 else np.nan,
                             total_score=total if valid and b%2==0 else np.nan,planned_reward=w[i],
                             attempt=log.get('attempt',np.nan),behavior_valid=valid,behavior_reason=reason,
                             behavior_include=valid and decision=='include',
                             after_break=b%2==0 and i>=count//2,
                             prior_consistent=(int(x[2]==(c['prior'][r]>.5)) if valid and b%2==0 else np.nan),
                             outcome_seed=int(plan['outcomeSeed']),timing_seed=int(plan['timingSeed']),
                             acquisition_version=str(plan['acquisitionVersion']),checkpoint_only=fallback))
        if not fallback and b%2==0 and all(row['behavior_valid'] for row in rows[-count:]):
            if num(d.get(f'totalScore{r+1}'))!=total:
                for row in rows[-count:]:
                    row.update(behavior_valid=False,behavior_include=False,behavior_reason='total_score_mismatch')
    estimates=[]
    for i in range(1,5):
        point=num(est.get(f'point{i}')); bounds=arr(est.get(f'range{i}',[np.nan,np.nan]))
        estimates.append(dict(subject=subject,measurement=i,point=point,lower=num(bounds[0]) if len(bounds)==2 else np.nan,
                              upper=num(bounds[1]) if len(bounds)==2 else np.nan,decision=decision))
    return pd.DataFrame(rows),logs,mouse,pd.DataFrame(estimates)

def mouse_metrics(obj,b,log,c):
    require(int(obj['trial'])==b.trial_id and int(obj['block'])==b.block_index and obj['attempt']==b.attempt,'Mouse ID/attempt mismatch')
    s=np.asarray(obj['samples'],float); rect=np.asarray(obj['rects'],float)
    require(s.ndim==2 and s.shape[1]==5 and len(s)>=2 and np.isfinite(s).all(),'Invalid mouse samples')
    require(rect.shape==(2,4) and np.isfinite(rect).all() and np.all(rect[:,2:]>rect[:,:2]),'Bad button rectangles')
    t,x,y,l,a=s.T; xy=s[:,1:3]; dt=np.diff(t)
    require(t[0]>=0 and np.all(dt>0) and np.isin(s[:,3:],[0,1]).all() and np.all(l<=a),'Mouse timestamp/button invalid')
    require(abs(t[-1]-b.rt_sec)<.005 and abs(obj['stimulus']-log['stimulus'])<.005 and abs(obj['response']-log['response'])<.005,'Mouse RT/Flip mismatch')
    require(l[-1]==1 and a[-2]==0,'Final click not a new left click')
    chosen=0 if b.choice==1 else 1
    def inside(z,r): return np.all((z>=r[:2])&(z<=r[2:]),axis=-1)
    require(inside(xy[-1],rect[chosen]),'Click endpoint incompatible with choice')
    new=np.r_[False,(a[:-1]==0)&(l[1:]==1)]
    require(not np.any(new[:-1]&(inside(xy[:-1],rect[0])|inside(xy[:-1],rect[1]))),'Earlier valid click')
    centers=(rect[:,:2]+rect[:,2:])/2
    # Stimulus geometry from actual file; original x-start centered, y-start above buttons.
    scale=np.linalg.norm(centers[0]-centers[1])/2
    centerx=centers[:,0].mean()
    # For V3.3 button centers at 0.6*screenY.
    origin=np.array([centerx,centers[:,1].mean()/1.2])
    start_offset=float(np.linalg.norm(xy[0]-origin))
    quality=(t[0]<=c['mouse_gap_max_ms']/1000 and dt.max()<=c['mouse_gap_max_ms']/1000 and start_offset<=c['mouse_start_tolerance_px'])
    d=np.linalg.norm(np.diff(xy,axis=0),axis=1)
    # Signed horizontal displacement toward bet; positive toward the chosen alternative after recoding.
    sign=np.sign(centers[0,0]-centers[1,0]); bet_x=(x-centerx)*sign/scale
    toward=bet_x*(1 if b.choice==1 else -1)
    pathlen=d.sum(); straight=np.linalg.norm(xy[-1]-xy[0])
    # Area between actual path and endpoint chord: signed perpendicular deviation, time-normalized.
    chord=xy[-1]-xy[0]
    cross=chord[0]*(y-y[0])-chord[1]*(x-x[0])
    dev=cross/max(straight,1)/scale
    moved=np.flatnonzero(np.linalg.norm(xy-xy[0],axis=1)>=10)
    m=dict(mouse_valid=quality,mouse_reason='' if quality else 'sampling_or_start_offset_review',
           mouse_n=len(t),mouse_first_ms=t[0]*1000,mouse_max_gap_ms=dt.max()*1000,mouse_start_offset_px=start_offset,
           mouse_path_px=pathlen,mouse_efficiency=straight/pathlen if pathlen else np.nan,
           mouse_opposite_excursion=max(0,-toward.min()),mouse_max_deviation=np.max(abs(dev)),
           mouse_abs_auc=(np.trapezoid if hasattr(np,'trapezoid') else np.trapz)(abs(dev),t)/(t[-1]-t[0]),mouse_movement_onset_sec=t[moved[0]] if len(moved) else np.nan,
           mouse_reversals=int(np.sum(np.diff(np.sign(np.diff(x)[abs(np.diff(x))>=2]))!=0)),
           mouse_unchosen_entries=int(np.sum(np.diff(np.r_[False,inside(xy,rect[1-chosen])].astype(int))==1)))
    # Normalized time trajectory; do not extrapolate earlier than first recorded sample.
    grid=np.linspace(0,1,101); ft=t/b.rt_sec
    curve=pd.DataFrame(dict(t_norm=grid,bet_x=np.interp(grid,ft,bet_x,left=np.nan,right=np.nan),
                            y_norm=np.interp(grid,ft,(y-origin[1])/scale,left=np.nan,right=np.nan)))
    return m,curve

def parse_asc(path):
    """Recording-local parser. Ignore numeric calibration coefficients outside START/END.
    Do not reorder duplicate/out-of-order real samples; fail the affected recording only.
    """
    records=[]; rec=None; calibration=[]; counts=Counter(); setting={}
    with open(path,encoding='utf-8',errors='replace') as f:
        for line in f:
            a=line.split()
            if not a: continue
            tag=a[0]
            if tag=='MSG' and len(a)>2:
                t=num(a[1]); msg=' '.join(a[2:])
                if msg.startswith(('!CAL VALIDATION','!CAL CALIBRATION','THRESHOLDS','PUPIL_DATA_TYPE','ELCL_PROC','RECCFG')):
                    calibration.append(dict(time=t,message=msg))
                    if msg.startswith(('THRESHOLDS','PUPIL_DATA_TYPE','ELCL_PROC','RECCFG')): setting[msg.split()[0]]=msg
                if rec is not None: rec['messages'].append((t,msg))
            elif tag=='START':
                if rec is not None: counts['nested_start']+=1
                rec=dict(start=num(a[1]),end=None,eyes=[],rate=np.nan,mode='',samples=[],t=[],events=[],onsets=[],messages=[],bad=0,setting=setting.copy(),pupil_type='')
                records.append(rec)
            elif tag=='END':
                if rec is None: counts['orphan_end']+=1
                else: rec['end']=num(a[1])
                rec=None
            elif rec is not None:
                if tag=='PUPIL' and len(a)>1: rec['pupil_type']=a[1]
                elif tag=='SAMPLES':
                    rec['eyes']=[e for e in ('LEFT','RIGHT') if e in a]
                    rec['rate']=num(a[a.index('RATE')+1]) if 'RATE' in a and a.index('RATE')+1<len(a) else np.nan
                    rec['mode']='GAZE' if 'GAZE' in a else 'other'
                elif tag in ('EBLINK','SBLINK','EFIX','ESACC') and len(a)>=3:
                    counts[tag]+=1
                    if tag=='SBLINK': rec['onsets'].append((a[1][0],num(a[2])))
                    elif tag=='EBLINK' and len(a)>=5: rec['events'].append((a[1][0],num(a[2]),num(a[3])+1))
                elif re.fullmatch(r'\d+(?:\.\d+)?',tag):
                    if not rec['eyes'] or len(a)<1+3*len(rec['eyes']):
                        rec['bad']+=1; continue
                    row=[np.nan]*6; ok=True
                    for j,e in enumerate(rec['eyes']):
                        v=a[1+j*3:4+j*3]; vals=[num(q) for q in v]
                        if any(q!='.' and not np.isfinite(k) for q,k in zip(v,vals)): ok=False
                        k=0 if e=='LEFT' else 3; row[k:k+3]=vals
                    if not ok: rec['bad']+=1; continue
                    rec['t'].append(num(tag)); rec['samples'].append(row)
            elif re.fullmatch(r'\d+(?:\.\d+)?',tag): counts['outside_numeric']+=1
    for r in records:
        r['t']=np.asarray(r['t']); r['samples']=np.asarray(r['samples'],float).reshape(-1,6)
    return records,calibration,counts

def event_marks(rec,b,log,c):
    msg=rec['messages']; tid=int(b.trial_id); block=int(b.block_index)
    def one(p):
        hit=[(t,re.fullmatch(p,m)) for t,m in msg if re.fullmatch(p,m)]
        require(len(hit)==1,f'missing/duplicate marker: {p}')
        return hit[0]
    def integer(p,expected):
        t,m=one(p); require(int(m[1])==expected,f'mismatch: {p}'); return t
    require(rec['end'] is not None and rec['rate']==c['expected_hz'] and rec['mode']=='GAZE','Unsupported/incomplete recording')
    require(rec['bad']==0 and len(rec['t'])>0 and np.all(np.diff(rec['t'])>0) and np.all(rec['t']==np.round(rec['t'])),'Malformed/duplicate/nonmonotonic samples')
    integer(r'ATTEMPT_ID (\d+)',b.attempt); integer(r'BLOCK_INDEX (\d+)',block); integer(r'TRIAL_IN_BLOCK (\d+)',b.trial_in_block)
    one('VERSION 3'); one('BLOCK_PHASE '+('RES' if b.feedback else 'NORES'))
    eye=one(r'EYE_USED (LEFT|RIGHT)')[1][1]; require(eye in rec['eyes'],'EYE_USED not in header')
    gate=one('FIXATION_CHECK_START')[0]; gateend=one('FIXATION_CHECK_SUCCESS')[0]
    base=one('BASELINE_ONSET')[0]; stim=one('STIMULUS_ONSET')[0]; resp=one('RESPONSE_MADE')[0]; end=one('ITI_OFFSET')[0]
    prefix='RES' if b.feedback else 'NORES'; one(fr'{prefix}_TRIAL_{tid}_FIX_ONSET')
    it=one(fr'{prefix}_TRIAL_{tid}_ITI_ONSET')[0]; integer(fr'DBG_CHOICE {tid} (\d+)',b.choice)
    win={'gate':(gate,gateend),'baseline':(base,stim),'decision':(stim,resp),'iti':(it,end)}
    pairs=[(base,stim,'baseline','stimulus'),(stim,resp,'stimulus','response'),(it,end,'iti','itiEnd')]
    if b.feedback:
        ex=one(fr'RES_TRIAL_{tid}_EXPECTANCY_ONSET')[0]
        fb=integer(fr'RES_TRIAL_{tid}_FB_ONSET_SCORE_(-?\d+)',b.score)
        integer(r'OUTCOME (\d+)',b.reward)
        _,m=one(fr'DBG_SCORE {tid} (-?\d+) (-?\d+)')
        require(int(m[1])==b.score and int(m[2])==b.total_score,'EDF score mismatch')
        one('FB_OFFSET')
        win.update(expect=(ex,fb),feedback=(fb,it))
        pairs.extend([(ex,fb,'expect','feedback'),(fb,it,'feedback','iti')])
        order=[gate,gateend,base,stim,resp,ex,fb,it,end]
    else:
        co=integer(fr'NORES_TRIAL_{tid}_RESP_(\d+)',b.choice); win['confirm']=(co,it)
        pairs.append((co,it,'confirm','iti')); order=[gate,gateend,base,stim,resp,co,it,end]
    require(np.isfinite(order).all() and np.all(np.diff(order)>=0) and rec['start']<=gate<end<=rec['end'] and one('TRIAL_RESULT 0')[0]>=end,'Phase order/recording bounds')
    require(all(y>x for x,y in win.values()),'Zero length phase')
    require(all(abs((y-x)-1000*(num(log.get(lb))-num(log.get(la))))<=c['timing_tolerance_ms'] for x,y,la,lb in pairs),'PTB/Host phase duration mismatch')
    return eye,win

def clean_pupil(raw,obs,events,c,cuts,strict=False):
    n=len(raw); good=obs & np.isfinite(raw)&(raw>0)
    # Long observed invalid and absent hardware timestamps cannot be repaired.
    loss=~obs
    for a,b in runs(~good):
        if b-a>=c['long_loss_ms']: loss[a:b]=True
    core=np.zeros(n,bool); possible=np.zeros(n,bool); padded=np.zeros(n,bool); probable=np.zeros(n,bool)
    eventrows=[]
    for a,b in sorted(set(events)):
        lo,hi=max(0,a),min(n,b)
        if hi<=lo: continue
        missing=(~good[lo:hi]).sum(); duration=b-a
        # Non-overlapping event can cross a phase boundary; count onset only, but never interpolate across cut.
        shape=False
        if missing:
            missing_ix=np.flatnonzero(~good[lo:hi])+lo
            u,v=missing_ix[0],missing_ix[-1]+1
            def dip(x):
                x=x[np.isfinite(x)&(x>0)]
                return len(x)>=25 and np.min(x[-10:])<.95*np.median(x[:len(x)//2])
            shape=dip(raw[max(0,u-70):u]) and dip(raw[v:min(n,v+70)][::-1])
        valid=(a>=0 and b<=n and c['blink_min_ms']<=duration<=c['blink_max_ms'] and missing>0 and not loss[lo:hi].any())
        if strict: valid=valid and missing/(hi-lo)>=.5 and shape
        kind='probable_blink' if valid else ('tracking_loss' if loss[lo:hi].any() or duration>c['blink_max_ms'] else 'possible_blink')
        core[lo:hi]=True
        if valid: probable[lo:hi]=True
        else: possible[lo:hi]=True
        p=c['blink_pad_ms']; padded[max(0,lo-p):min(n,hi+p)]=True
        eventrows.append(dict(start_index=a,end_index=b,duration_ms=duration,missing_ms=missing,edge_shape=shape,classification=kind))
    # A missing sample outside device event is unknown even if in padding.
    unknown=(~good & ~core & ~loss)
    candidate=good & ~loss & ~padded
    artifacts=np.zeros(n,bool)
    # Relative adjacent-sample jump: conservative local diagnostic; mark both sides.
    denom=np.maximum(np.minimum(raw[:-1],raw[1:]),1)
    jump=candidate[:-1]&candidate[1:]&(np.abs(np.diff(raw))/denom>c['pupil_jump_fraction_per_ms'])
    artifacts[:-1]|=jump; artifacts[1:]|=jump
    unknown|=artifacts
    measured=candidate & ~artifacts
    values=np.where(measured,raw,np.nan)
    gaps=[]
    for a,b in runs(~measured):
        is_blink=(probable[a:b].any() and not (possible[a:b]|unknown[a:b]|loss[a:b]).any())
        kind='probable_blink' if is_blink else ('tracking_loss' if loss[a:b].any() else 'unknown_loss')
        if not a or b==n or any(a<=q<=b for q in cuts): why='boundary'
        elif loss[a:b].any(): why='recording_or_long_loss'
        elif b-a>(c['blink_gap_max_ms'] if is_blink else c['unknown_gap_max_ms']): why='too_long'
        else:
            values[a:b]=np.linspace(raw[a-1],raw[b],b-a+2)[1:-1]; why='interpolated'
        gaps.append(dict(start_index=a,end_index=b,classification=kind,reason=why,raw_missing_ms=int((~good[a:b]).sum())))
    filled=np.isfinite(values)&~measured
    # No smoothing across boundaries. 50ms robust median within valid runs; use same processing for all phases.
    bounds=sorted(set([0,n]+[int(x) for x in cuts if 0<x<n]))
    for u,v in zip(bounds,bounds[1:]):
        for a,b in runs(np.isfinite(values[u:v])):
            sl=slice(u+a,u+b)
            values[sl]=pd.Series(values[sl]).rolling(51,center=True,min_periods=1).median()
    # Blink exposure: real observed valid signal or plausible device blink, not other invalid data.
    exposure=obs & ~loss & ~possible & ~artifacts & (good|probable)
    return dict(good=good,measured=measured,filled=filled,values=values,loss=loss,unknown=unknown,exposure=exposure,artifacts=artifacts),eventrows,gaps

def eye_metrics(rec,b,log,c,strict,calibration):
    eye,windows=event_marks(rec,b,log,c)
    start=int(windows['gate'][0]); end=int(windows['iti'][1])
    grid=np.arange(start,end); ix=(rec['t']>=start)&(rec['t']<end)
    idx=rec['t'][ix].astype(int)-start; data=np.full((len(grid),3),np.nan); obs=np.zeros(len(grid),bool)
    k=0 if eye=='LEFT' else 3
    data[idx]=rec['samples'][ix,k:k+3]; obs[idx]=True
    events=[(int(a)-start,int(z)-start) for e,a,z in rec['events'] if e==eye[0] and np.isfinite([a,z]).all() and z>a and a<end and z>start]
    valid_events=set((e,a) for e,a,z in rec['events'])
    orphan=sum(1 for e,a in rec['onsets'] if e==eye[0] and start<=a<end and (e,a) not in valid_events)
    cuts=[int(q)-start for x in windows.values() for q in x]
    masks,events,gaps=clean_pupil(data[:,2],obs,events,c,cuts,strict)
    # Fixed equal-duration feedback window, with actual stimulus offset checked.
    w=dict(windows); w['trial']=(start,end)
    stim=windows['decision'][0]; w['decision_base']=(stim-500,stim)
    if b.feedback:
        fb,offset=windows['feedback']; ex=windows['expect'][0]
        w['feedback_base']=(fb-c['feedback_baseline_ms'],fb)
        w['feedback_primary']=(fb+c['primary_feedback_ms'][0],fb+c['primary_feedback_ms'][1])
        w.update(feedback_early=(fb,fb+500),feedback_late=(fb+1500,fb+1950))
    latest=[x['time'] for x in calibration if x['time']<=start and x['message'].startswith('!CAL VALIDATION') and ' ERROR ' in x['message']]
    seg=max(latest) if latest else -1
    settings=json.dumps(rec['setting'],sort_keys=True,ensure_ascii=False)
    meta=dict(eye=eye,calibration_epoch=seg,settings_signature=hashlib.sha256(settings.encode()).hexdigest()[:12],
              pupil_type=rec['pupil_type'],orphan_blinks=orphan)
    def metric(name,a,z):
        i,j=int(a)-start,int(z)-start; n=j-i; ok=n>0 and 0<=i<j<=len(grid)
        if name=='decision_base': ok=ok and a>=windows['baseline'][0]
        if name.startswith('feedback_') and name!='feedback_base': ok=ok and z<=windows['feedback'][1]
        if name=='feedback_base': ok=ok and a>=windows['expect'][0]
        row=dict(window=name,start_ms=a,end_ms=z,duration_ms=n,**meta)
        if not ok:
            return dict(row,pupil_valid=False,pupil_valid80=False,blink_valid=False,reason='window_outside_phase')
        sl=slice(i,j); raw=data[sl,2]; measured=masks['measured'][sl]; usable=np.isfinite(masks['values'][sl])
        good=masks['good'][sl]; coverage=obs[sl].mean(); interp=masks['filled'][sl].mean()
        gaze=np.isfinite(data[sl,:2]).all(1)&(data[sl,:2]>-32768).all(1)
        same=np.r_[False,(data[i+1:j]==data[i:j-1]).all(1)]&good&gaze
        flat=max([v-u+1 for u,v in runs(same)]+[0])
        # long exact repeats of all three channels: review only; no automatic physiology claim.
        review=flat>=c['flatline_review_ms']
        pupil_ok=coverage>=c['coverage_min'] and usable.mean()>=c['usable_min'] and interp<=c['interpolated_max'] and not review
        ev=[x for x in events if i<=x['start_index']<j]
        probable=sum(x['classification']=='probable_blink' for x in ev)
        possible=sum(x['classification']=='possible_blink' for x in ev)
        loss_events=sum(x['classification']=='tracking_loss' for x in ev)
        exposure=int(masks['exposure'][sl].sum())
        blink_ok=coverage>=c['coverage_min'] and exposure/n>=c['blink_exposure_min'] and not orphan and not review
        return dict(row,coverage=coverage,raw_valid=good.mean(),raw_valid_observed=good.sum()/obs[sl].sum() if obs[sl].any() else np.nan,
                    clean_measured=measured.mean(),interpolated=interp,usable=usable.mean(),unknown_loss_ms=int(masks['unknown'][sl].sum()),
                    tracking_loss_ms=int(masks['loss'][sl].sum()),pupil_valid=pupil_ok,pupil_valid80=pupil_ok and usable.mean()>=.8,
                    pupil_mean=np.nanmean(masks['values'][sl]) if pupil_ok else np.nan,raw_pupil_mean=np.mean(raw[good]) if good.any() else np.nan,
                    gaze_valid=gaze.mean(),gaze_sd_px=float(np.sqrt(np.var(data[sl,:2][gaze],axis=0).sum())) if gaze.any() else np.nan,
                    max_exact_repeat_ms=flat,flatline_review=review,artifact_ms=int(masks['artifacts'][sl].sum()),blink_valid=blink_ok,
                    blink_count=probable,possible_blinks=possible,tracking_loss_events=loss_events,blink_exposure_ms=exposure,
                    blink_rate_min=probable*60000/exposure if blink_ok and exposure else np.nan,
                    reason='flatline_review' if review else ('' if pupil_ok else 'pupil_qc'))
    rows=[metric(name,a,z) for name,(a,z) in w.items()]
    metrics={r['window']:r for r in rows}; curves=[]
    if b.feedback and metrics['feedback_base'].get('pupil_valid'):
        baseline=metrics['feedback_base']['pupil_mean']; fb,offset=windows['feedback']
        for rel in range(0,2000,c['feedback_curve_bin_ms']):
            a=fb+rel; z=a+c['feedback_curve_bin_ms']
            r=metric('feedback_curve',a,z)
            curves.append(dict(time_ms=rel+c['feedback_curve_bin_ms']/2,valid=r['pupil_valid'],
                               delta=r.get('pupil_mean',np.nan)-baseline,pct=100*(r.get('pupil_mean',np.nan)-baseline)/baseline))
    for x in events+gaps:
        x['start_ms']=x.pop('start_index')+start; x['end_ms']=x.pop('end_index')+start
    return rows,events,gaps,curves,meta

def process_subject(row,c,strict,converter,work):
    subject=row['subject']; path=Path(row['session']); decision=row['decision']
    beh,logs,mouse,est=behavior(path,subject,c,decision)
    frames=defaultdict(list); frames['behavior'].append(beh); frames['estimation'].append(est)
    asc=Path(row['asc']) if row.get('asc') else None
    if asc is None and row.get('edf'):
        edf=Path(row['edf'])
        if not converter: frames['issues'].append(dict(subject=subject,modality='eye',issue='EDF only; supply --edf2asc or ASC'))
        else:
            dest=work/'converted'; dest.mkdir(exist_ok=True)
            asc=dest/f'{subject}.asc'
            cmd=[converter,'-y',str(edf),str(asc)]
            try:
                proc=subprocess.run(cmd,capture_output=True,text=True,errors='replace',timeout=300)
                (dest/f'{subject}.log').write_text(proc.stdout+'\n'+proc.stderr)
            except (OSError,subprocess.TimeoutExpired) as exc:
                frames['issues'].append(dict(subject=subject,modality='eye',issue=f'Converter error: {exc}')); proc=None; asc=None
            if proc is not None and proc.returncode!=0:
                frames['issues'].append(dict(subject=subject,modality='eye',issue=f'edf2asc returned {proc.returncode}; verify export manually'))
                asc=None
    success=defaultdict(list); cal=[]
    if asc is not None and asc.exists():
        try:
            records,cal,counts=parse_asc(asc)
            frames['calibration'].extend(dict(subject=subject,**x) for x in cal)
            for rec in records:
                ids=[int(m.split()[1]) for _,m in rec['messages'] if re.fullmatch(r'TRIALID \d+',m)]
                codes=[int(m.split()[1]) for _,m in rec['messages'] if re.fullmatch(r'TRIAL_RESULT \d+',m)]
                frames['attempts'].append(dict(subject=subject,start_ms=rec['start'],end_ms=rec['end'],trial_id=ids[0] if len(ids)==1 else np.nan,
                                               result=codes[0] if len(codes)==1 else np.nan,rows=len(rec['t']),malformed=rec['bad']))
                if len(ids)==1 and codes==[0]: success[ids[0]].append(rec)
                elif len(ids)>1 or (ids and len(codes)!=1):
                    frames['issues'].append(dict(subject=subject,modality='eye',issue=f'ambiguous recording {rec["start"]}'))
            frames['issues'].append(dict(subject=subject,modality='eye',issue='ASC counts '+str(dict(counts))))
        except Exception as err:
            success.clear(); frames['issues'].append(dict(subject=subject,modality='eye',issue=str(err)))
    else: frames['issues'].append(dict(subject=subject,modality='eye',issue='No verified ASC'))
    for b in beh.itertuples():
        key=dict(subject=subject,trial_id=b.trial_id,block_index=b.block_index,trial_in_block=b.trial_in_block)
        if not b.behavior_valid: continue
        try:
            standalone=(path if path.is_dir() else path.parent)/f'mouse_T{b.trial_id:03d}.mat'
            m=mouse.get(b.trial_id)
            if standalone.exists():
                m2=readmat(standalone)['mouse']
                if m is not None:
                    for field in ('trial','block','attempt','stimulus','response','rects','samples'):
                        require(np.array_equal(m[field],m2[field]),'Embedded/standalone mouse mismatch')
                m=m2
            require(m is not None,'Missing mouse')
            mm,curve=mouse_metrics(m,b,logs[b.trial_id],c)
            mm['mouse_include']=mm['mouse_valid'] and b.behavior_include and row['mouse_decision']=='include'
            frames['mouse'].append(dict(key,**mm))
            if mm['mouse_include']: frames['mouse_curve'].append(curve.assign(**key,choice=b.choice))
        except Exception as err: frames['mouse'].append(dict(key,mouse_valid=False,mouse_include=False,mouse_reason=str(err)))
        try:
            require(len(success[b.trial_id])==1,'Missing or duplicate successful ASC recording')
            ws,ev,gs,cu,meta=eye_metrics(success[b.trial_id][0],b,logs[b.trial_id],c,strict,cal)
            for x in ws:
                x['pupil_include']=x['pupil_valid'] and b.behavior_include and row['eye_decision']=='include'
                x['blink_include']=x['blink_valid'] and b.behavior_include and row['eye_decision']=='include'
            for name,table in [('eye_windows',ws),('blink_events',ev),('gaps',gs),('pupil_curve',cu)]:
                frames[name].extend(dict(key,**x) for x in table)
            frames['eye_trial'].append(dict(key,eye_matched=True,**meta))
        except Exception as err:
            frames['eye_trial'].append(dict(key,eye_matched=False,eye_reason=str(err)))
    return {k:pd.concat([x if isinstance(x,pd.DataFrame) else pd.DataFrame([x]) for x in v],ignore_index=True) for k,v in frames.items() if v}

def discover(root,out):
    """Generate a review-first manifest; no automatic inclusion of new subjects."""
    root=Path(root).resolve(); sessions=[]
    for p in sorted(root.rglob('plan.mat')):
        try:
            plan=readmat(p)['plan']; subject=subject_id(plan['subject'])
            if list(arr(plan['counts']))!=[10,40,10,80] or bool(plan.get('simulated',True)): continue
            asc=[x for x in root.rglob('*.asc') if x.stem.lower() in (subject.lower(),f's{int(subject[1:])}')]
            edf=[x for x in root.rglob('*.edf') if x.stem.lower() in (subject.lower(),f's{int(subject[1:])}')]
            sessions.append(dict(subject=subject,session=str(p.parent),asc=str(asc[0]) if len(asc)==1 else '',
                                edf=str(edf[0]) if len(edf)==1 else '',decision='review',eye_decision='review',mouse_decision='review',
                                notes='check file pairing; duplicate paths not auto-selected'))
        except Exception as exc: print(f'Skip {p}: {exc}')
    # Final behavior backups also contain plan and mouseTrials. Prefer existing acquisition folder.
    known={x['subject'] for x in sessions}
    for p in sorted(root.rglob('*.mat')):
        if not re.match(r'(?i)exp_sub',p.name): continue
        try:
            plan=readmat(p)['plan']; subject=subject_id(plan['subject'])
            if subject in known or list(arr(plan['counts']))!=[10,40,10,80] or bool(plan.get('simulated',True)): continue
            asc=[x for x in root.rglob('*.asc') if x.stem.lower() in (subject.lower(),f's{int(subject[1:])}')]
            edf=[x for x in root.rglob('*.edf') if x.stem.lower() in (subject.lower(),f's{int(subject[1:])}')]
            sessions.append(dict(subject=subject,session=str(p),asc=str(asc[0]) if len(asc)==1 else '',
                                 edf=str(edf[0]) if len(edf)==1 else '',decision='review',eye_decision='review',mouse_decision='review',
                                 notes='final MAT backup; verify version and pairing'))
        except Exception as exc: print(f'Skip {p}: {exc}')
    existing=pd.read_csv(out,dtype=str).fillna('') if Path(out).exists() else pd.DataFrame()
    d=pd.DataFrame(sessions,columns=['subject','session','asc','edf','decision','eye_decision','mouse_decision','notes'])
    if len(existing):
        d=d[~d.subject.isin(existing.subject)]; d=pd.concat([existing,d],ignore_index=True)
    require(not d.subject.duplicated().any(),'Duplicate subject session found; resolve manually')
    csvwrite(d,out)
    return d

def fingerprint(row,c,strict,converter):
    paths=[]
    if Path(row['session']).is_file(): paths.append(Path(row['session']))
    elif Path(row['session']).exists(): paths+=list(Path(row['session']).glob('*.mat'))
    paths += [Path(row[k]) for k in ('asc','edf') if row.get(k) and Path(row[k]).exists()]
    # Source/config changes invalidate cache, not mtimes alone.
    info=dict(row=row,config=c,strict=strict,converter=converter,code=sha(Path(__file__)),
              files={str(p):sha(p) for p in sorted(set(paths))})
    return hashlib.sha256(json.dumps(info,sort_keys=True).encode()).hexdigest()

def run(manifest,out,c,strict=False,converter=None,force=False,overrides=None):
    manifest=Path(manifest).resolve(); out=Path(out).resolve(); out.mkdir(parents=True,exist_ok=True)
    d=pd.read_csv(manifest,dtype=str).fillna('')
    require(set(['subject','session','asc','edf','decision','eye_decision','mouse_decision'])<=set(d.columns),'Manifest columns missing')
    d.subject=d.subject.map(subject_id); require(not d.subject.duplicated().any(),'Duplicate subject')
    for k in ['decision','eye_decision','mouse_decision']: require(d[k].isin(['include','review','exclude']).all(),'Invalid decision')
    merged=defaultdict(list); status=[]
    cache=out/'cache'; cache.mkdir(exist_ok=True)
    for row in d.to_dict('records'):
        s=row['subject']
        for k in ('session','asc','edf'):
            if row[k]: row[k]=str((manifest.parent/row[k]).resolve())
        folder=cache/s; folder.mkdir(exist_ok=True); marker=folder/'fingerprint.json'
        try:
            sig=fingerprint(row,c,strict,converter)
            if not force and marker.exists() and json.loads(marker.read_text())['hash']==sig:
                names=json.loads(marker.read_text())['tables']
                result={k:pd.read_parquet(folder/f'{k}.parquet') for k in names}; cached=True
            else:
                marker.unlink(missing_ok=True)
                result=process_subject(row,c,strict,converter,folder); cached=False
                for k,v in result.items(): v.to_parquet(folder/f'{k}.parquet',index=False)
                marker.write_text(json.dumps(dict(hash=sig,tables=list(result),schema=SCHEMA)))
            for k,v in result.items(): merged[k].append(v)
            status.append(dict(subject=s,status='processed',cached=cached,decision=row['decision'],eye_decision=row['eye_decision'],mouse_decision=row['mouse_decision'],fingerprint=sig))
        except Exception as e: status.append(dict(subject=s,status='error',error=str(e),decision=row['decision']))
    tables={k:pd.concat(v,ignore_index=True) for k,v in merged.items()}
    st=pd.DataFrame(status); csvwrite(st,out/'session_status.csv')
    # Manual exclusion only, with reason. Keep raw/valid metrics; never promote failed QC.
    if overrides:
        ov=pd.read_csv(overrides,dtype=str).fillna('')
        require(set(['subject','trial_id','modality','reason'])<=set(ov.columns),'Override columns missing')
        ov.subject=ov.subject.map(subject_id); ov.trial_id=ov.trial_id.astype(int)
        require(ov.modality.isin(['behavior','eye','pupil','blink','mouse']).all() and ov.reason.str.strip().ne('').all(),'Bad override modality/reason')
        require(not ov.duplicated(['subject','trial_id','modality']).any(),'Duplicate override')
        csvwrite(ov,out/'applied_overrides.csv')
        for x in ov.itertuples():
            for name,flag,mods in [('behavior','behavior_include',['behavior']),('eye_windows','pupil_include',['behavior','eye','pupil']),('eye_windows','blink_include',['behavior','eye','blink']),('mouse','mouse_include',['behavior','mouse'])]:
                if name in tables and x.modality in mods:
                    f=tables[name]; sel=f.subject.eq(x.subject)&f.trial_id.eq(x.trial_id)
                    f.loc[sel,flag]=False
    else: (out/'applied_overrides.csv').unlink(missing_ok=True)
    # Remove previous aggregate outputs on changed cohort (never raw files).
    names=['behavior','estimation','eye_windows','blink_events','gaps','eye_trial','mouse','mouse_curve','pupil_curve','attempts','calibration','issues']
    for k in names:
        q=out/f'{k}.csv'
        if k in tables: csvwrite(tables[k],q)
        else: q.unlink(missing_ok=True)
    if 'behavior' not in tables: raise ValueError('No behavior tables; check session_status.csv')
    from summarize import summarize
    summarize(tables,out,c)
    (out/'run_config.json').write_text(json.dumps(dict(schema=SCHEMA,config=c,strict=strict,manifest=sha(manifest)),indent=2))
    return tables

def main():
    p=argparse.ArgumentParser(); sub=p.add_subparsers(dest='cmd',required=True)
    q=sub.add_parser('discover'); q.add_argument('root'); q.add_argument('manifest')
    q=sub.add_parser('run'); q.add_argument('manifest'); q.add_argument('out'); q.add_argument('--config',default=HERE/'config.json'); q.add_argument('--strict-blink',action='store_true'); q.add_argument('--edf2asc'); q.add_argument('--force',action='store_true'); q.add_argument('--overrides')
    a=p.parse_args()
    if a.cmd=='discover': print(discover(a.root,a.manifest).to_string(index=False))
    else: run(a.manifest,a.out,loadconfig(a.config),a.strict_blink,a.edf2asc,a.force,a.overrides)
if __name__=='__main__': main()
