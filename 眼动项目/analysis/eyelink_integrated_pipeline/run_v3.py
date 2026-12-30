"""EyeLink V3. Run after run_eyelink_workflow_v5. All intervals half-open, ms."""
import argparse
from pathlib import Path
import numpy as np
import pandas as pd
from scipy.io import loadmat


def runs(mask):
    edges = np.flatnonzero(np.diff(np.r_[False, mask, False]))
    return zip(edges[::2], edges[1::2])


def side(x):
    x = str(x).lower().strip()
    if x in ('mono','monocular'):
        return 'mono'
    return {'0':'left','0.0':'left','l':'left','1':'right','1.0':'right','r':'right'}.get(x,x)


def process(raw, observed, lost, events, eye, cuts, step=1, pad=50, limit=500, rule="device", evidence=None):
    if rule not in ("device","strict"):
        raise ValueError("Unknown blink rule")
    n = len(raw)
    good = observed & np.isfinite(raw) & (raw > 0)
    loss = lost | ~observed
    probable = np.zeros(n,bool)
    uncertain = probable.copy()
    core = probable.copy()
    audit = []
    # Retain the V3 edge test as evidence. Only the strict profile requires it.
    def dip(x):
        x = x[np.isfinite(x) & (x>0)]
        if len(x)*step < 25:
            return False
        ref = np.median(x[:len(x)//2])
        return np.min(x[-max(1,10//step):]) < .95*ref

    normalized={(a,b,side(e)) for a,b,e in events}
    for a,b,e in sorted(normalized):
        e = side(e)
        if e in ('left','right') and e != eye:
            continue
        lo,hi = max(0,a),min(n,b)
        if hi<=lo:
            continue
        missing = np.flatnonzero(~good[lo:hi])+lo
        shape = False
        if missing.size:
            u,v = missing[0],missing[-1]+1
            shape = dip(raw[max(0,u-70//step):u]) and dip(raw[v:v+70//step][::-1])
        duration = (b-a)*step
        same_eye = e == eye and eye in ('left','right','mono')
        plausible = same_eye and 50 <= duration <= 500 and a >= 0 and b <= n
        strict_ok = plausible and missing.size >= .5*(hi-lo) and shape
        device_ok = plausible and missing.size > 0
        if loss[lo:hi].any():
            label='tracking_loss'
        elif strict_ok or (rule == 'device' and device_ok):
            label='probable_blink'
        else:
            label='possible_blink'
        if evidence is not None:
            evidence.append((e,eye,missing.size*step,missing.size/(hi-lo),shape,
                             strict_ok and not loss[lo:hi].any(),rule))
        audit.append((a,b,label))
        core[lo:hi]=True
        mask=probable if label=='probable_blink' else uncertain
        mask[max(0,lo-pad//step):hi+pad//step]=True
    # A raw loss extending outside a device event cannot borrow the blink limit.
    unknown = ~good & ~core & ~loss
    # Retain legacy MAD and velocity checks outside padded events.
    candidate=good & ~loss & ~probable & ~uncertain
    artifacts=np.zeros(n,bool)
    if candidate.sum()>=10:
        center=np.median(raw[candidate])
        mad=np.median(abs(raw[candidate]-center))
        if mad>0:
            artifacts |= candidate & (abs(raw-center)>6*1.4826*mad)
        artifacts[1:] |= candidate[1:] & candidate[:-1] & (abs(np.diff(raw))/step>75)
    unknown |= artifacts
    clean = candidate & ~artifacts
    values = np.where(clean,raw,np.nan)
    gaps=[]
    for a,b in runs(~clean):
        region=slice(a,b)
        blink=probable[region].all() and not (uncertain[region]|unknown[region]).any()
        kind='probable_blink' if blink else 'unknown_loss'
        if uncertain[region].any():
            kind='possible_blink'
        if loss[region].any():
            kind='recording_gap' if not observed[region].all() else 'tracking_loss'
            reason='loss_or_interruption'
        elif not a or b==n or any(a<=c<=b for c in cuts):
            reason='boundary'
        elif (b-a)*step > (limit if blink else 150):
            reason='too_long'
        else:
            reason='interpolated'
            values[a:b]=np.linspace(raw[a-1],raw[b],b-a+2)[1:-1]
        gaps.append((a*step,b*step,kind,reason,(~good[region]).sum()*step,
                     (good[region]&~core[region]&(probable[region]|uncertain[region])).sum()*step))
    filled=np.isfinite(values)&~clean
    # Split even valid runs at stimulus and feedback. No forward leakage into baselines.
    bounds=sorted({0,n,*cuts})
    for start,end in zip(bounds,bounds[1:]):
        for a,b in runs(np.isfinite(values[start:end])):
            sl=slice(start+a,start+b)
            values[sl]=pd.Series(values[sl]).rolling(max(1,250//step),center=True,min_periods=1).median()
    return good,clean,filled,values,audit,gaps


def analyze(folder, mat=None, pad=50, limit=500, rule='device', pilot=False, mono_eye=None):
    folder=Path(folder)
    subject=folder.name
    def read(name,**kw):
        return pd.read_csv(folder/f'{subject}_{name}.csv',**kw)
    trials=read('trial_summary')
    samples=read('pupil_samples',usecols=lambda x:x in
                 ['time','pupil_size_raw','confirmed_tracking_loss'])
    blinks=read('blink_events').drop_duplicates(['blink_start_time','blink_end_time','event_eye'])
    if pilot:
        if 'task_version' in trials and trials.task_version.eq(3).any():
            raise ValueError('V3 data cannot be run as pilot')
        completed=trials.loc[trials.block_index.eq(4)].copy()
        if not np.array_equal(completed.trial_in_block,np.arange(1,61)):
            raise ValueError('Expected exactly 60 ordered pilot conflict trials')
    else:
        data=loadmat(mat,simplify_cells=True)
        plan=data['plan']
        if str(plan.get('acquisitionVersion','')) in ('3.4','3.4.1'):
            # A full behavior session is not necessarily a full eye session.
            for key in ('log1','log2','log3','log4'):
                for rec in np.asarray(data[key],dtype=object).reshape(-1):
                    if not isinstance(rec,dict) or rec.get('eye_status')!='eye_ok':
                        raise ValueError('V3.4 degraded eye trial: review audit and use an explicit partial-eye analysis; no automatic inclusion')
        if plan.get('simulated', False):
            raise ValueError('Dummy acquisition excluded')
        if plan['version']!=3 or int(subject[1:])!=plan['subject']:
            raise ValueError('MAT subject/version mismatch')
        completed=trials.loc[trials.result_code==0].copy()
        if not (completed.task_version.eq(3).all() and np.array_equal(completed.trial_id,np.arange(1,141))):
            raise ValueError('Expected 140 unique completed V3 trials, in order')
    if completed.recorded_eye.map(side).eq('mono').any():
        # A single recorded channel plus only one event side allows matching.
        # Never infer a side from pupil amplitude or pool two event streams.
        blinks.loc[blinks.event_eye.isna(),'event_eye']='mono'
        sides=set(blinks.event_eye.map(side))
        if sides - {'left','right','mono'}:
            raise ValueError(f'Unrecognized device eye code: {sides}')
        known=sides - {'mono'}
        if len(known)>1 and mono_eye not in ('left','right'):
            raise ValueError('Both blink sides present. Verify acquisition eye and specify --mono-eye')
        if mono_eye and known and mono_eye not in known:
            raise ValueError('Selected eye missing from device events')
        selected=mono_eye or next(iter(known),'mono')
        completed.loc[completed.recorded_eye.map(side).eq('mono'),'recorded_eye']=selected
        if len(known)<=1:
            blinks.loc[blinks.event_eye.map(side).eq('mono'),'event_eye']=selected
    times=samples.time.to_numpy()
    if not np.all(np.diff(times)>0):
        raise ValueError('Non-monotone or duplicated timestamps')
    if len(times)<2:
        raise ValueError('Missing sample stream')
    step=int(np.median(np.diff(times)))
    if np.median(np.diff(times))!=step or step not in (1,2) or not np.all(times==np.round(times)):
        raise ValueError('Expected 1000/500 Hz integer-ms timestamps')
    rows,details,episodes=[],[],[]
    if not pilot:
        if not np.array_equal(np.sum(plan['win'][np.isfinite(plan['win'])].reshape(-1,20),axis=1),
                              [14,14,12,12,12,12]):
            raise ValueError('Quota mismatch')
        for name,shape in zip(('nores1','haveres1','nores2','haveres2'),
                              ((10,2),(40,4),(10,2),(80,4))):
            if data[name].shape!=shape:
                raise ValueError(f'Unexpected behavior shape for {name}')
    for r in completed.itertuples():
        if pilot:
            tid=int(r.global_trial_id)
            block=4
            i=int(r.trial_in_block)-1
            behavior=[np.nan]*4
            win=np.nan
            fb=True
        else:
            tid=int(r.trial_id)
            block=int(np.searchsorted([10,50,60,140],tid))+1
            i=tid-[1,11,51,61][block-1]
            if (r.block_index,r.trial_in_block)!=(block,i+1):
                raise ValueError(f'Bad mapping at {tid}')
            behavior=data[['nores1','haveres1','nores2','haveres2'][block-1]][i]
            if behavior[0] not in (0,1) or not np.isfinite(behavior[1]) or behavior[1]<=0:
                raise ValueError(f'Invalid response at {tid}')
            win=plan['win'][tid-1]
            fb=block%2==0
            if fb and (r.outcome!=win or behavior[2]!=win or behavior[3]!=behavior[0]*(2*win-1)):
                raise ValueError(f'Feedback mismatch at {tid}')
            if not fb and (np.isfinite(r.feedback_onset_time) or np.isfinite(win)):
                raise ValueError('Unexpected no-feedback outcome')
        start,end=int(r.trial_start_time),int(r.trial_end_time)
        grid=np.arange(start,end,step)
        s=samples.iloc[np.searchsorted(times,start):np.searchsorted(times,end)]
        if step==2 and len(s) and (s.time.iloc[0]-start)%2:
            start+=1
            grid=np.arange(start,end,step)
        s=s.set_index('time').reindex(grid)
        obs=np.isin(grid,times[np.searchsorted(times,start):np.searchsorted(times,end)])
        lost=np.zeros(len(grid),bool)
        if 'confirmed_tracking_loss' in s:
            lost=s.confirmed_tracking_loss.eq(1).to_numpy()
        ev=blinks[(blinks.blink_start_time<end)&(blinks.blink_end_time>=start)]
        events=[((int(e.blink_start_time)-start)//step,(int(e.blink_end_time)-start)//step+1,e.event_eye)
                for e in ev.itertuples()]
        if not (start<r.stimulus_onset_time<r.response_made_time<r.iti_onset_time<=end):
            raise ValueError(f'Invalid order at {tid}')
        if fb and not (r.response_made_time<=r.expectancy_onset_time<r.feedback_onset_time<r.iti_onset_time):
            raise ValueError(f'Invalid feedback order at {tid}')
        windows={'trial':(start,end),'decision_base':(r.stimulus_onset_time-500,r.stimulus_onset_time),
                 'decision':(r.stimulus_onset_time,r.response_made_time),'iti':(r.iti_onset_time,end)}
        if pilot and r.iti_onset_time==end:
            windows.pop('iti')  # legacy trial end often coincides with ITI onset
        cuts=[r.stimulus_onset_time]
        if fb:
            f=r.feedback_onset_time
            cuts.append(f)
            windows.update(feedback_base=(f-500,f),early=(f,f+500),mid=(f+500,f+1500),primary=(f+500,f+2000),
                           expectancy=(r.expectancy_onset_time,f))
        if any(not np.isfinite([a,b]).all() or b<=a for a,b in windows.values()):
            raise ValueError(f'Invalid markers at {tid}')
        evidence=[]
        good,clean,filled,y,audit,gaps=process(s.pupil_size_raw.to_numpy(float),obs,lost,
            events,side(r.recorded_eye),[np.searchsorted(grid,c) for c in cuts],step,pad,limit,rule,evidence)
        details.extend((tid,start+a*step,start+b*step,k,*evrow) for (a,b,k),evrow in zip(audit,evidence))
        episodes.extend((tid,*g) for g in gaps)
        row=dict(rule=rule,subject=subject,trial_id=tid,block_index=block,trial_in_block=i+1,
                 choice=behavior[0],rt=behavior[1],outcome=win,score=behavior[3] if fb else np.nan)
        for key,(a,b) in windows.items():
            sl=slice(*np.searchsorted(grid,[a,b]))
            expected=max(1, int(np.ceil((b-start)/step)-np.ceil((a-start)/step)))
            observed=obs[sl].sum()
            usable=np.isfinite(y[sl]).sum()
            exposure=(obs[sl]&~lost[sl]).sum()*step
            metrics=dict(coverage=observed/expected,raw_valid=good[sl].sum()/expected,
                raw_valid_observed=good[sl].sum()/observed if observed else np.nan,
                clean_measured=clean[sl].sum()/expected,interpolated=filled[sl].sum()/expected,
                usable=usable/expected,exposure_ms=exposure)
            ok=(metrics['coverage']>=.95 and metrics['usable']>=.70 and metrics['interpolated']<=.30
                and a>=start and b<=end and (key!='primary' or r.iti_onset_time>=b))
            metrics['pass']=ok
            metrics['interpolation_dependency']=filled[sl].sum()/usable if usable else np.nan
            metrics['mean']=np.nanmean(y[sl]) if ok else np.nan
            metrics['unknown_loss_ms']=0
            for u,v,kind,_,_,pad_ms in gaps:
                if kind=='unknown_loss':
                    metrics['unknown_loss_ms']+=max(0,min(b,start+v)-max(a,start+u))
            for kind in ['probable_blink','possible_blink','tracking_loss']:
                count=sum(a<=start+j*step<b and k==kind for j,_,k in audit)
                metrics[kind]=count if exposure else np.nan
            if side(r.recorded_eye) not in ('left','right','mono'):
                metrics['probable_blink']=np.nan
            metrics['blink_rate_per_min']=metrics['probable_blink']*60000/exposure if exposure else np.nan
            metrics['blink_probability_indicator']=int(metrics['probable_blink']>0) if exposure and np.isfinite(metrics['probable_blink']) else np.nan
            row.update({key+'_'+k:v for k,v in metrics.items()})
        if fb:
            # Never substitute this matched sensitivity check for historical metrics.
            row['mid80_retained']=int(all(row[k+'_pass'] and row[k+'_usable']>=.8
                                         for k in ('feedback_base','mid')))
            row['mid_delta']=row['mid_mean']-row['feedback_base_mean']
            row['feedback_delta']=row['primary_mean']-row['feedback_base_mean']
        rows.append(row)
    prefix='pilot' if pilot else 'v31'
    out=folder/f'{prefix}_{rule}_pad{pad}_limit{limit}'
    out.mkdir(exist_ok=True)
    result=pd.DataFrame(rows)
    result.to_csv(out/'trial_metrics.csv',index=False)
    result.query('block_index==4').to_csv(out/'conflict.csv',index=False)
    pd.DataFrame(details,columns=['trial_id','start','end_exclusive','classification','event_eye','analysis_eye','missing_ms',
        'missing_fraction','edge_shape','strict_pass','rule']).to_csv(out/'events.csv',index=False)
    pd.DataFrame(episodes,columns=['trial_id','start_ms','end_ms','class','reason','raw_missing_ms','padding_ms']).to_csv(out/'gaps.csv',index=False)
    return result


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('subject_folder')
    p.add_argument('behavior_mat')
    p.add_argument('--pad',type=int,choices=[10,25,50],default=50)
    p.add_argument('--limit',type=int,choices=[300,400,500],default=500)
    p.add_argument('--rule',choices=['device','strict'],default='device')
    p.add_argument('--mono-eye',choices=['left','right'])
    a=p.parse_args()
    print(analyze(a.subject_folder,a.behavior_mat,a.pad,a.limit,a.rule,mono_eye=a.mono_eye).shape)
