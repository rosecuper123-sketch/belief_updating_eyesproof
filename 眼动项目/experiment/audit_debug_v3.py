"""Independent MAT/EDF-ASC audit for real-device debug sessions.
Python 3.10+, numpy, scipy. Never modifies acquisition or formal preprocessing.
"""
import argparse, csv, math, re, shutil, subprocess, zipfile
from collections import Counter
from pathlib import Path
import numpy as np
from scipy.io import loadmat

def readmat(path):
    return loadmat(path, simplify_cells=True)
def arr(x): return np.asarray(x).reshape(-1)
def fnum(x):
    try: return float(x)
    except (ValueError, TypeError): return math.nan
def records(x):
    if isinstance(x, dict): return [x]
    return list(np.asarray(x, dtype=object).reshape(-1))
def savecsv(p, rows):
    if not rows:
        p.write_text('',encoding='utf-8'); return
    fields=list(dict.fromkeys(k for r in rows for k in r))
    with p.open('w',newline='',encoding='utf-8-sig') as f:
        w=csv.DictWriter(f,fieldnames=fields); w.writeheader(); w.writerows(rows)
def parse_asc(path):
    """Read standard edf2asc sample/event export (GAZE, not -e or -s only)."""
    trials=[]; current=None; recording=None; recs=[]; eyes=[]; rate=None; modes=set()
    ts=[]; values=[]; blink=[]; counts=Counter()
    with path.open(encoding='utf-8',errors='replace') as f:
        for line in f:
            a=line.split()
            if not a: continue
            if a[0]=='SAMPLES' and recording is not None:
                if 'GAZE' not in a or 'RATE' not in a or a[-1]=='RATE' or fnum(a[a.index('RATE')+1])!=1000:
                    counts['bad_header']+=1
                eyes=[e for e in ('LEFT','RIGHT') if e in a]
                modes.update(eyes)
                if 'RATE' in a and a.index('RATE')+1<len(a): rate=fnum(a[a.index('RATE')+1])
            elif a[0]=='START' and len(a)>1:
                eyes=[]; recording={'start':fnum(a[1]),'end':None,'offset':len(ts),'messages':[]}; recs.append(recording); current=None
            elif a[0]=='END' and len(a)>1:
                if recording is None: counts['orphan_end']+=1
                else:
                    recording['end']=fnum(a[1])
                    first=recording['offset']
                    if not eyes or len(ts)==first: counts['empty_recording']+=1
                    elif ts[first]!=recording['start'] or ts[-1]!=recording['end']-1 or np.any(np.diff(ts[first:])!=1):
                        counts['noncontiguous']+=1
                recording=None; current=None
            elif a[0]=='MSG' and len(a)>2:
                t=fnum(a[1]); m=' '.join(a[2:])
                if re.fullmatch(r'TRIALID \d+',m):
                    current={'id':int(m.split()[1]),'messages':[],'recording':recording}
                    trials.append(current)
                if recording is not None: recording['messages'].append((t,m))
                if current is not None: current['messages'].append((t,m))
            elif a[0]=='EBLINK' and len(a)>=5:
                blink.append((a[1],fnum(a[2]),fnum(a[3]))); counts['EBLINK']+=1
            elif a[0] in ('SBLINK','EFIX','ESACC'):
                counts[a[0]]+=1
            elif re.fullmatch(r'\d+(?:\.\d+)?',a[0]):
                if recording is None:
                    counts['outside_numeric_ignored']+=1
                    continue
                t=fnum(a[0]); row=[math.nan]*6
                if not eyes or len(a)<1+3*len(eyes): counts['unparsed_samples']+=1
                else:
                    for j,e in enumerate(eyes):
                        k=0 if e=='LEFT' else 3
                        fields=a[1+3*j:4+3*j]
                        if any(x!='.' and not math.isfinite(fnum(x)) for x in fields): counts['unparsed_samples']+=1
                        row[k:k+3]=[fnum(v) for v in fields]
                ts.append(t); values.append(row)
    t=np.array(ts); v=np.array(values,dtype=float).reshape(-1,6)
    return trials,recs,t,v,blink,rate,counts,modes

def audit(session, asc=None, converter=None):
    session=Path(session); failures=[]; warnings=[]; notes=[]; rows=[]; segments=[]; attempts=[]
    def fail(s): failures.append(s)
    def warn(s): warnings.append(s)
    def check(ok,msg):
        if not ok: fail(msg)
    if not (session/'plan.mat').exists():
        (session/'audit.md').write_text('# FAIL: plan.mat missing; acquisition stopped before plan creation. See MATLAB console.\n',encoding='utf-8')
        with zipfile.ZipFile(session/'debug_feedback.zip','w',zipfile.ZIP_DEFLATED) as z:
            for name in ('audit.md','diagnostic.log','matlab_console.txt','debug_config.mat'):
                if (session/name).exists(): z.write(session/name,name)
        return 'FAIL'
    cfg=readmat(session/'debug_config.mat')['cfg']
    profile=cfg['profile']; edf=session/cfg['edfName']
    plan=readmat(session/'plan.mat')['plan']
    formal=profile=='formal'
    modern=plan.get('acquisitionVersion') in ('3.3','3.4','3.4.1') or formal
    if formal:
        check(cfg['sizeMode']=='full','Formal sessions require full plan')
        check(cfg['edfName']==f"S{int(plan['subject']):02d}.edf",'Subject/EDF mismatch')
        if not edf.exists(): edf=session.parent.parent/'eyedata'/cfg['edfName']
    n=arr(plan['counts']).astype(int); starts=arr(plan['starts']).astype(int)
    expected=44 if cfg['sizeMode']=='quick' else 140
    check(np.array_equal(n,[2,20,2,20] if expected==44 else [10,40,10,80]),'Unexpected trial counts')
    check(np.array_equal(starts,np.cumsum([1,*n[:3]])),'Plan trial starts incorrect')
    win,iti,expect=[arr(plan[k]).astype(float) for k in ('win','iti','expect')]
    check(len(win)==len(iti)==len(expect)==expected,'Plan array length mismatch')
    check(int(plan['outcomeSeed'])!=int(plan['timingSeed']),'Seeds identical')
    check(not bool(plan['simulated']),'Not a real EyeLink plan')
    check(np.all((iti>=1)&(iti<=1.5)),'ITI out of range')
    for b,(start,count) in enumerate(zip(starts,n),1):
        ix=slice(start-1,start-1+count)
        if b%2==0:
            check(np.all((expect[ix]>=.8)&(expect[ix]<=1.2)),f'B{b} expectation out of range')
            for a in range(start-1,start-1+count,20):
                check(np.all(np.isin(win[a:a+20],[0,1])) and sum(win[a:a+20])== (14 if b==2 else 12),f'B{b} quota wrong at {a+1}')
        else: check(np.all(np.isnan(win[ix])) and np.all(np.isnan(expect[ix])),f'B{b} no-feedback plan contains outcome')
    ifi=math.nan
    if (session/'display.mat').exists():
        ifi=fnum(readmat(session/'display.mat')['frameInterval'])
    tolerance=max(.025,2*ifi) if np.isfinite(ifi) else .035
    if not np.isfinite(ifi): warn('Missing display refresh interval')
    screenmode=profile=='screens'
    if screenmode: warn('Screens profile: screenshot overhead invalidates timing certification; use timing run.')
    mat=session/'behavior.mat'
    if not mat.exists():
        fail('Final behavior.mat missing; session incomplete. See block checkpoints.')
        for checkpoint in sorted(session.glob('S*_B*.mat')):
            try:
                bad=readmat(checkpoint); notes.append(f'Checkpoint {checkpoint.name}: last saved i={bad.get("i")}; not necessarily completed in EDF')
            except Exception as e: warn(f'Cannot read checkpoint {checkpoint.name}: {e}')
    if mat.exists():
        m=readmat(mat)
        if modern:
            bundle=records(m.get('mouseTrials',[]))
            check(len(bundle)==expected,'Incomplete mouseTrials in behavior.mat')
            for key in ('subject','timingSeed','outcomeSeed','win','iti','expect','counts','starts'):
                check(np.array_equal(m['plan'][key],plan[key],equal_nan=True),f'behavior/plan mismatch: {key}')
        pairs=[('nores1','log1'),('haveres1','log2'),('nores2','log3'),('haveres2','log4')]
        for k in range(1,5):
            e=m.get('estimation',{}); point=fnum(e.get('point'+str(k))); bounds=arr(e.get('range'+str(k),[]))
            check(len(bounds)==2 and 0<=bounds[0]<=point<=bounds[1]<=100,f'Estimation {k} missing/invalid')
        for b,(start,count,(key,lg)) in enumerate(zip(starts,n,pairs),1):
            beh=np.atleast_2d(m[key]); logs=records(m[lg]); total=100
            check(len(beh)==len(logs)==count,f'B{b}: behavior/log dimensions disagree')
            check(beh.shape[1]==(4 if b%2==0 else 2),f'B{b}: wrong behavior columns')
            for j,(r,l) in enumerate(zip(beh,logs)):
                tid=start+j; er=[]; timing=[]
                def ck(ok,msg):
                    if not ok: er.append(msg)
                rr={'trial':tid,'block':b,'attempt':l.get('attempt'),'choice':r[0],'rt_s':r[1]}
                if plan.get('acquisitionVersion') in ('3.4','3.4.1'):
                    rr['eye_status']=l.get('eye_status','unverified')
                    if rr['eye_status'] != 'eye_ok': fail(f'T{tid}: eye status {rr["eye_status"]}; behavioral records retained, not full eye certification')
                ck(l.get('id')==tid,'MAT trial ID'); ck(r[0] in (0,1),'choice'); ck(np.isfinite(r[1]) and r[1]>0,'RT')
                names=['baseline','stimulus','response']+(['expect','feedback'] if b%2==0 else ['confirm'])+['iti','itiEnd']
                vals=[fnum(l.get(x)) for x in names]
                ck(np.isfinite(vals).all() and np.all(np.diff(vals)>=0),'MAT phase times/order')
                ck(abs(vals[2]-vals[1]-r[1])<.001,'MAT RT timestamp')
                durations=[('baseline',vals[1]-vals[0],float(plan['baseline'])),('iti',vals[-1]-vals[-2],iti[tid-1])]
                if b%2==0:
                    total+=r[3]
                    ck(r[2]==win[tid-1],'outcome vs plan'); ck(r[3]==r[0]*(2*r[2]-1),'score arithmetic')
                    rr.update(win=r[2],score=r[3],total=total)
                    durations.extend([('expect',vals[4]-vals[3],expect[tid-1]),('feedback',vals[5]-vals[4],float(plan['feedback']))])
                else: durations.append(('confirm',vals[4]-vals[3],1))
                for name,actual,target in durations:
                    rr[name+'_actual_ms']=actual*1000; rr[name+'_target_ms']=target*1000
                    if not np.isfinite(actual) or abs(actual-target)>tolerance: timing.append(name)
                for field in ('stimMiss','fbMiss','itiMiss'):
                    if field in l: rr[field]=l[field]
                rr.update(mat_errors=';'.join(er),ptb_timing_flags=';'.join(timing),_log=l)
                if er: fail(f'T{tid}: '+','.join(er))
                if timing and not screenmode: fail(f'T{tid}: PTB duration outside {tolerance*1000:.1f} ms tolerance: '+','.join(timing))
                rows.append(rr)
            if b%2==0:
                check(total==m['totalScore'+str(b//2)],f'B{b}: total token count mismatch')
    if not edf.exists() or edf.stat().st_size==0: fail('EDF missing/empty')
    else: notes.append(f'EDF size: {edf.stat().st_size} bytes')
    if asc is None:
        asc=edf.with_suffix('.asc')
        if not asc.exists():
            executable=converter or shutil.which('edf2asc')
            if executable and edf.exists():
                try:
                    p=subprocess.run([str(executable),str(edf)],capture_output=True,text=True,errors='replace',timeout=180)
                    (session/'edf2asc.log').write_text(p.stdout+'\n'+p.stderr,encoding='utf-8')
                    if p.returncode: warn(f'edf2asc exit {p.returncode}')
                except (OSError,subprocess.TimeoutExpired) as e: warn(f'edf2asc: {e}')
    asc=Path(asc)
    if not asc.exists(): warn('EDF content NOT RUN: export EDF to ASC with SR Research edf2asc, then rerun with --asc.')
    else:
        tr,recs,t,v,blinks,rate,counts,modes=parse_asc(asc)
        check(len(t)>0,'ASC missing sample rows'); check(len(tr)>0,'ASC missing TRIALID markers')
        check(rate==1000,'ASC sampling-rate header not 1000 Hz (or absent)')
        check(counts['unparsed_samples']==0,'ASC sample layout missing/unsupported')
        check(not any(counts[k] for k in ('bad_header','empty_recording','orphan_end')), 'Invalid ASC block/header')
        mapped=[id(x['recording']) for x in tr if x['recording'] is not None]
        check(len(mapped)==len(tr) and len(set(mapped))==len(mapped),'Trial attempts must map one-to-one to distinct recording intervals')
        for rec in recs:
            if id(rec) not in mapped:
                suspicious=any(re.search(r'(^TRIAL|^BLOCK_|^ATTEMPT|^STIMULUS|^RESPONSE|^OUTCOME|^DBG_|^VERSION |^BASELINE|_ONSET|^ITI_)',m) for _,m in rec['messages'])
                if rec['end'] is None or suspicious: fail(f'Unmapped recording with trial evidence or unclosed: {rec["start"]}')
                else: warn(f'Closed extra recording without trial markers at {rec["start"]}–{rec["end"]}; manually verify calibration/diagnostic origin')

        if counts['noncontiguous']: warn(f"Review {counts['noncontiguous']} recordings with timing gaps or boundary discrepancies")
        check(np.all(np.diff(t)>0),'ASC sample timestamps out of order')
        if len(t): notes.append(f'ASC samples={len(t)}, START/END recordings={len(recs)}, eyes={sorted(modes)}, header rate={rate}, events={dict(counts)}')
        check(all(r['end'] is not None for r in recs),'Unclosed recording interval')
        successes={}; seen=Counter()
        for item in tr:
            tid=item['id']; msg=item['messages']; seen[tid]+=1
            def first(pattern):
                hit=[(a,re.fullmatch(pattern,b)) for a,b in msg if re.fullmatch(pattern,b)]
                return hit[0] if len(hit)==1 else (math.nan,None)
            result=first(r'TRIAL_RESULT (\d+)')[1]
            code=int(result.group(1)) if result else None
            attempts.append({'trial':tid,'attempt':seen[tid],'result':code,'recording_closed':bool(item['recording'] and item['recording']['end'] is not None)})
            check(code in (0,1,2),f'T{tid} attempt {seen[tid]} missing/duplicate result')
            if code==0:
                check(tid not in successes,f'T{tid} duplicate success')
                successes[tid]=(item,seen[tid])
        check(sorted(successes)==list(range(1,expected+1)),'EDF completed trial IDs incomplete or unexpected')
        for rr in rows:
            tid=rr['trial']; b=rr['block']; errs=[]; tmflags=[]
            if tid not in successes: rr['edf_errors']='no completed EDF trial'; continue
            item,a=successes[tid]; msg=item['messages']; log=rr['_log']
            if a!=rr['attempt']: errs.append('attempt number vs EDF attempt order')
            def marker(pattern):
                hit=[(t,re.fullmatch(pattern,m)) for t,m in msg if re.fullmatch(pattern,m)]
                if len(hit)!=1: errs.append('missing/duplicate '+pattern); return math.nan,None
                return hit[0]
            def integer(pattern,expected):
                _,match=marker(pattern)
                if match and int(match.group(1))!=expected: errs.append('mismatch '+pattern)
            integer(r'ATTEMPT_ID (\d+)',rr['attempt']); integer(r'BLOCK_INDEX (\d+)',b)
            integer(r'TRIAL_IN_BLOCK (\d+)',tid-starts[b-1]+1)
            marker('BLOCK_PHASE '+('RES' if b%2==0 else 'NORES')); marker('VERSION 3')
            marker('FIXATION_CHECK_SUCCESS'); marker('FIXATION_CHECK_START')
            _,eye=marker(r'EYE_USED (LEFT|RIGHT)')
            gate=next((x for x,m in msg if m=='FIXATION_CHECK_START'),math.nan)
            good=next((x for x,m in msg if m=='FIXATION_CHECK_SUCCESS'),math.nan)
            if np.isfinite(gate) and np.isfinite(good) and good-gate<400: errs.append('fixation gate under 400 ms')
            choice_time=marker('STIMULUS_ONSET')[0]; response_time=marker('RESPONSE_MADE')[0]
            base=marker('BASELINE_ONSET')[0]; end=marker('ITI_OFFSET')[0]
            prefix='RES' if b%2==0 else 'NORES'
            marker(fr'{prefix}_TRIAL_{tid}_FIX_ONSET')
            it=marker(fr'{prefix}_TRIAL_{tid}_ITI_ONSET')[0]
            integer(fr'DBG_CHOICE {tid} (\d+)',rr['choice'])
            intervals=[('gate',gate,good),('baseline',base,choice_time),('decision',choice_time,response_time)]
            edf_pairs=[('baseline',base,choice_time,'baseline','stimulus'),('rt',choice_time,response_time,'stimulus','response'),('iti',it,end,'iti','itiEnd')]
            if b%2==0:
                ex=marker(fr'RES_TRIAL_{tid}_EXPECTANCY_ONSET')[0]
                fb,mm=marker(fr'RES_TRIAL_{tid}_FB_ONSET_SCORE_(-?\d+)')
                if mm and int(mm.group(1))!=rr['score']: errs.append('feedback score mismatch')
                integer(r'OUTCOME (\d+)',rr['win']); marker('FB_OFFSET')
                _,mm=marker(fr'DBG_SCORE {tid} (-?\d+) (-?\d+)')
                if mm and (int(mm.group(1))!=rr['score'] or int(mm.group(2))!=rr['total']): errs.append('DBG_SCORE mismatch')
                intervals.extend([('expect',ex,fb),('feedback',fb,it)])
                edf_pairs.extend([('expect',ex,fb,'expect','feedback'),('feedback',fb,it,'feedback','iti')])
                order=[gate,good,base,choice_time,response_time,ex,fb,it,end]
            else:
                co,mm=marker(fr'NORES_TRIAL_{tid}_RESP_(\d+)')
                if mm and int(mm.group(1))!=rr['choice']: errs.append('confirm choice mismatch')
                intervals.append(('confirm',co,it)); edf_pairs.append(('confirm',co,it,'confirm','iti'))
                order=[gate,good,base,choice_time,response_time,co,it,end]
            intervals.append(('iti',it,end))
            if not np.isfinite(order).all() or np.any(np.diff(order)<0): errs.append('EDF event order/absence')
            result_time=marker('TRIAL_RESULT 0')[0]
            if not np.isfinite(result_time) or result_time<end: errs.append('success before ITI end')
            rec=item['recording']
            if rec is None or rec['end'] is None or not (rec['start']<=gate<=end<=rec['end']): errs.append('recording does not cover phase markers')
            for label,x,y,la,lb in edf_pairs:
                delta=y-x-1000*(fnum(log.get(lb))-fnum(log.get(la)))
                rr[label+'_edf_minus_ptb_ms']=delta
                if not np.isfinite(delta) or abs(delta)>max(30,tolerance*1000): tmflags.append(label)
            eye_name=eye.group(1) if eye else None; k=0 if eye_name=='LEFT' else 3
            for label,x,y in intervals:
                if not (np.isfinite(x) and np.isfinite(y) and y>x and rate and rate>0 and eye_name): continue
                mask_slice=slice(*np.searchsorted(t,[x,y],side='left'))
                vt=v[mask_slice,k:k+3]; tt=t[mask_slice]
                theoretical=(y-x)*rate/1000
                pu=np.isfinite(vt[:,2])&(vt[:,2]>0)
                gaze=np.isfinite(vt[:,:2]).all(axis=1)&(vt[:,:2]>-32768).all(axis=1)
                unique,first_ix=np.unique(tt,return_index=True)
                n_valid=int(pu[first_ix].sum()); n_gaze=int(gaze[first_ix].sum())
                overlap=np.zeros(len(unique),dtype=bool)
                selected_blinks=[(lo,hi) for e,lo,hi in blinks if e in (eye_name,eye_name[0]) and lo<y and hi>=x]
                for lo,hi in selected_blinks: overlap|=(unique>=lo)&(unique<=hi)
                segments.append(dict(trial=tid,block=b,phase=label,eye=eye_name,duration_ms=y-x,expected_samples=theoretical,observed_rows=len(tt),unique_samples=len(unique),coverage=len(unique)/theoretical,raw_pupil_valid=n_valid/theoretical,raw_gaze_valid=n_gaze/theoretical,missing_expected_samples=max(0,round(theoretical)-len(unique)),blink_onsets=sum(x<=lo<y for lo,hi in selected_blinks),blink_overlap_samples=int(overlap.sum()),invalid_pupil_inside_blink=int((~pu[first_ix]&overlap).sum()),unknown_invalid_pupil_samples=int((~pu[first_ix]&~overlap).sum()),duplicate_timestamps=len(tt)-len(unique),max_sample_gap_ms=float(np.max(np.diff(unique))) if len(unique)>1 else math.nan))
            rr['edf_errors']=';'.join(errs); rr['edf_timing_flags']=';'.join(tmflags)
            if errs: fail(f'T{tid}: '+','.join(errs))
            if tmflags and not screenmode: fail(f'T{tid}: EDF/PTB timestamp duration mismatch: '+','.join(tmflags))
        for seg in segments:
            if seg['coverage']<.95 or seg['coverage']>1.05 or seg['duplicate_timestamps']>0:
                warn(f"T{seg['trial']} {seg['phase']} sample coverage={seg['coverage']:.3f}, duplicate={seg['duplicate_timestamps']}")
        if counts['SBLINK']!=counts['EBLINK']: warn('Device SBLINK/EBLINK counts differ; inspect recording boundaries and paired events.')
        if segments:
            notes.append('Per-phase raw pupil availability (median across trial windows; not post-interpolation):')
            for phase in sorted(set(r['phase'] for r in segments)):
                ss=[r for r in segments if r['phase']==phase]
                raw=np.array([r['raw_pupil_valid'] for r in ss])
                notes.append(f'{phase}: median={np.median(raw):.1%}, min={np.min(raw):.1%}, windows={len(ss)}, blink onsets={sum(r["blink_onsets"] for r in ss)}')
                if np.median(raw)<.70: warn(f'{phase}: median raw pupil availability below 70%; investigate recording, not a formal exclusion threshold')
        if not counts['EBLINK']: warn('No EBLINK detected; perform a deliberate blink in the feedback/ITI and retest. Absence does not prove blink recording is configured.')
        if len(t) and len(t)>1:
            dif=np.diff(t); notes.append(f'Median positive sample interval: {np.median(dif[dif>0]) if np.any(dif>0) else float("nan")} ms')
    logs=session/'diagnostic.log'
    if logs.exists():
        content=logs.read_text(encoding='utf-8',errors='replace')
        for line in content.splitlines():
            if re.search(r'command status=(?!0\b)-?\d+',line) or 'SCREEN_FAILED' in line or 'RUN_FAILED' in line: warn(line)
    shot=list((session/'screenshots').glob('*.png'))
    notes.append(f'Screenshots: {len(shot)}; profile={profile}; size={cfg["sizeMode"]}; expected={expected}; MAT completed={len(rows)}')
    if screenmode and not shot: fail('Screens profile: no screenshots')
    if screenmode:
        names=[p.stem[4:] for p in shot]
        for b in range(1,5):
            for stage in ('intro','baseline','choice','iti'):
                if f'B{b}_{stage}' not in names: warn(f'Missing screenshot B{b}_{stage}')
            for suffix in (['confirm_bet0','confirm_bet1'] if b%2 else ['expect','feedback_bet0_win0','feedback_bet0_win1','feedback_bet1_win0','feedback_bet1_win1']):
                if f'B{b}_{suffix}' not in names: warn(f'Uncaptured screenshot variant B{b}_{suffix}; check operator choices')

    display=readmat(session/'display.mat') if (session/'display.mat').exists() else {}
    if not {'screenX','screenY'}<=display.keys(): display=None
    paths=[]
    if modern or 'fontName' in cfg or any(session.glob('mouse_T*.mat')):
        if modern:
            check({p.name for p in session.glob('mouse_T*.mat')}=={f'mouse_T{i:03d}.mat' for i in range(1,expected+1)},'Mouse file set mismatch')
        for rr in rows:
            tid=rr['trial']
            try:
                mouse=readmat(session/f'mouse_T{tid:03d}.mat')['mouse']
                xy=np.asarray(mouse['samples'],dtype=float)
                if xy.ndim!=2 or xy.shape[1]!=5 or len(xy)<2 or not np.isfinite(xy).all():
                    raise ValueError('invalid trajectory')
                dt=np.diff(xy[:,0]); x,y=xy[-1,1:3]
                if modern:
                    check(np.all(np.isin(xy[:,3:],[0,1])) and np.all(xy[:,3]<=xy[:,4]),f'T{tid} button encoding')
                    check(xy[-1,3]==1 and xy[-2,4]==0,f'T{tid} expected new left click')
                    check(abs(rr['rt_s']-xy[-1,0])<1e-6,f'T{tid} mouse final sample vs RT')
                    if tid<=len(bundle):
                        check(all(np.array_equal(mouse[k],bundle[tid-1][k]) for k in ('trial','block','attempt','stimulus','response','rects','samples')),f'T{tid} mouseTrials mismatch')
                rect=mouse['rects'][0 if rr['choice']==1 else 1]
                check(mouse['trial']==tid and mouse['block']==rr['block'] and mouse['attempt']==rr['attempt'],f'T{tid} mouse ID')
                check(abs(mouse['stimulus']-rr['_log']['stimulus'])<1e-5 and abs(mouse['response']-rr['_log']['response'])<1e-5,f'T{tid} mouse timestamps')
                check(xy[0,0]>=0 and np.all(dt>=0) and 0<=rr['rt_s']-xy[-1,0]<.05,f'T{tid} mouse RT/order')
                check(xy[-1,4 if rr['block']%2==0 else 3]==1 and rect[0]<=x<=rect[2] and rect[1]<=y<=rect[3], f'T{tid} mouse endpoint')
                rr.update(mouse_n=len(xy),mouse_first_ms=1000*xy[0,0],mouse_median_dt_ms=1000*np.median(dt),mouse_max_dt_ms=1000*max(dt),mouse_path_px=np.linalg.norm(np.diff(xy[:,1:3],axis=0),axis=1).sum())
                paths.append((tid,xy,mouse['rects']))
                if display is not None:
                    size=np.array([display['screenX'],display['screenY']])
                    rr['mouse_start_offset_px']=np.linalg.norm(xy[0,1:3]-size/2)
                    if rr['mouse_start_offset_px']>30: warn(f'T{tid} start offset >30 px')
                    if np.any((xy[:,1:3]<0)|(xy[:,1:3]>=size)): warn(f'T{tid} cursor outside screen')
                if max(dt)>.05 or xy[0,0]>.05: warn(f'T{tid} mouse first sample or poll gap >50 ms')
            except Exception as exc: fail(f'T{tid} mouse file invalid: {exc}')
    if paths:
        notes.append(f'Mouse trajectories read: {len(paths)}/{expected}, samples={sum(len(x) for _,x,_ in paths)}')
        # Standalone SVG, one panel per trial. No plotting dependency.
        if display is not None:
            width,height=display['screenX'],display['screenY']
            svg=[f'<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="{220*((expected+3)//4)}">']
            for tid,xy,rects in paths:
                points=' '.join(f'{x:.1f},{y:.1f}' for x,y in xy[:,1:3])
                svg.append(f'<g transform="translate({320*((tid-1)%4)} {220*((tid-1)//4)})"><text x="8" y="18">T{tid:03}</text><svg y="23" width="316" height="194" viewBox="0 0 {width} {height}"><rect width="100%" height="100%" fill="#f4f5f6"/>')
                for x,y,u,w in rects:
                    svg.append(f'<rect x="{x}" y="{y}" width="{u-x}" height="{w-y}" stroke="#555" stroke-width="5" fill="none"/>')
                svg.append(f'<polyline points="{points}" fill="none" stroke="#2255aa" stroke-width="7"/>')
                for i,color in [(0,'green'),(-1,'red')]:
                    svg.append(f'<circle cx="{xy[i,1]}" cy="{xy[i,2]}" r="20" fill="{color}"/>')
                svg.append('</svg></g>')
            (session/'mouse_preview.svg').write_text(''.join(svg)+'</svg>',encoding='utf-8')
    for rr in rows: rr.pop('_log',None)
    savecsv(session/'trial_audit.csv',rows); savecsv(session/'segment_audit.csv',segments); savecsv(session/'attempt_audit.csv',attempts)
    if (session/'eye_faults.tsv').exists():
        for line in (session/'eye_faults.tsv').read_text(encoding='utf-8',errors='replace').splitlines():
            if any(k in line for k in ('CALL_ERROR','CALL_EXCEPTION','\tFAULT\t','DRIFT_SKIPPED','DRIFT_NOT_COMPLETED','SETUP_TIMEOUT','behavior_only','EDF transfer unverified')):
                warn('Eye runtime: '+line)
    if plan.get('acquisitionVersion') in ('3.4','3.4.1') and rows:
        notes.append('Behavior rows: '+str(len(rows))+'/'+str(expected)+'; eye status counts: '+repr(dict(Counter(r.get('eye_status','unverified') for r in rows))))
    state='FAIL' if failures else ('INCOMPLETE (EDF NOT VERIFIED)' if not asc.exists() else 'REVIEW' if warnings else 'PASS')
    if screenmode and state=='PASS': state='VISUAL ONLY'
    report=['# V3 acquisition audit (V3.3/V3.4)','',f'**{state}**','',*['- '+x for x in notes], '', '## Failures', *(['- '+x for x in failures] or ['None']), '', '## Warnings', *(['- '+x for x in warnings] or ['None']), '', '## Interpretation','- Screen capture is front-buffer readback, not physical display photometry; cursor/Host PC calibration may not appear.','- Timing profile tolerance = max(25 ms, two display frames); this is a commissioning check, not proof of hardware photon onset.','- Raw pupil availability is positive finite pupil samples / theoretical timestamps; recorded blink overlap comes from device events. Unknown invalid samples are not automatically blinks; no interpolation is run here.','- Review segment_audit.csv and all screenshots; absence of flags does not establish physiological validity.']
    (session/'audit.md').write_text('\n'.join(report)+'\n',encoding='utf-8')
    with zipfile.ZipFile(session/'debug_feedback.zip','w',zipfile.ZIP_DEFLATED) as z:
        for name in ('audit.md','mouse_preview.svg','trial_audit.csv','segment_audit.csv','attempt_audit.csv','diagnostic.log','matlab_console.txt','edf2asc.log','debug_config.mat','display.mat','plan.mat','behavior.mat','behavior_partial.mat','eye_faults.tsv','checkpoint.mat'):
            p=session/name
            if p.exists(): z.write(p,name)
        for p in shot: z.write(p,'screenshots/'+p.name)
        for p in session.glob('mouse_T*.mat'): z.write(p,p.name)
        for p in session.glob('S*_B*.mat'): z.write(p,p.name)
        for p in session.glob('trial_T*.mat'): z.write(p,p.name)
    print(state,session/'audit.md')
    return state

def main():
    p=argparse.ArgumentParser(); p.add_argument('session',type=Path); p.add_argument('--asc',type=Path); p.add_argument('--edf2asc',help='path to SR Research EDF2ASC executable')
    a=p.parse_args()
    try: audit(a.session,a.asc,a.edf2asc)
    except Exception as e:
        (a.session/'audit_error.txt').write_text(repr(e),encoding='utf-8'); raise
if __name__=='__main__': main()
