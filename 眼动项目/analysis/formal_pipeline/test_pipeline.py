"""Synthetic formal 140 trial fixture and edge-case tests. No actual patient data."""
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
import pandas as pd
from scipy.io import savemat
from preprocess import readmat,loadconfig,run,clean_pupil,parse_asc,process_subject,behavior
from model import replay,eligible,stan_data,export,align
import json
HERE=Path(__file__).parent
def synthetic(root,full=False):
    n=[2,20,2,20]; starts=[1,3,23,25]; N=44; win=np.full(N,np.nan); ex=np.full(N,np.nan); iti=np.full(N,1.2)
    win[2:22]=[1]*14+[0]*6; win[24:44]=[1]*12+[0]*8; ex[2:22]=1; ex[24:44]=1
    if full:
        n=[10,40,10,80]; starts=[1,11,51,61]; N=140
        win=np.full(N,np.nan); ex=np.full(N,np.nan); iti=np.full(N,1.2)
        win[10:50]=([1]*14+[0]*6)*2; win[60:]=([1]*12+[0]*8)*4
        ex[np.isfinite(win)]=1
    plan=dict(version=3,subject=1,acquisitionVersion='3.3',counts=n,starts=starts,win=win,expect=ex,iti=iti,outcomeSeed=1,timingSeed=2,baseline=.6,feedback=2,simulated=0)
    savemat(root/'plan.mat',{'plan':plan})
    savemat(root/'debug_config.mat',{'cfg':dict(profile='formal' if full else 'timing',sizeMode='full' if full else 'quick',fontName='SimSun',edfName='S01.edf' if full else 'D1234567.edf')})
    savemat(root/'display.mat',{'frameInterval':1/60,'screenX':1000,'screenY':1000})
    (root/'D1234567.edf').write_bytes(b'synthetic only')
    data={'estimation':{**{f'point{k}':30 if k==3 else 60 for k in range(1,5)},**{f'range{k}':[40,60] for k in range(1,5)}}}
    asc=[]; names=['nores1','haveres1','nores2','haveres2']
    # Each sample timestamp in ms; MAT timestamps in seconds.
    for b,(start,count,key) in enumerate(zip(starts,n,names),1):
        beh=[]; logs=[]; total=100
        for j in range(count):
            tid=start+j; t=tid*10000; choice=j%2; base=t+500; stim=base+600; resp=stim+500; post=resp+20
            prefix='RES' if b%2==0 else 'NORES'; a=1
            msg=[(t,f'TRIALID {tid}'),(t,f'BLOCK_INDEX {b}'),(t,f'BLOCK_PHASE {prefix}'),(t,f'TRIAL_IN_BLOCK {j+1}'),(t,'VERSION 3'),(t,'ATTEMPT_ID 1'),(t,'EYE_USED LEFT'),(t+50,'FIXATION_CHECK_START'),(t+450,'FIXATION_CHECK_SUCCESS'),(base,'BASELINE_ONSET'),(base,f'{prefix}_TRIAL_{tid}_FIX_ONSET'),(stim,'STIMULUS_ONSET'),(resp,'RESPONSE_MADE'),(resp+10,f'DBG_CHOICE {tid} {choice}')]
            l=dict(id=tid,attempt=a,baseline=base/1000,stimulus=stim/1000,response=resp/1000,stimMiss=-1)
            if b%2:
                it=post+1000; beh.append([choice,.5]); msg += [(post,f'NORES_TRIAL_{tid}_RESP_{choice}')]; l['confirm']=post/1000
            else:
                fb=post+1000; it=fb+2000; w=int(win[tid-1]); score=choice*(2*w-1); total+=score
                beh.append([choice,.5,w,score]); l.update(expect=post/1000,feedback=fb/1000,fbMiss=-1)
                msg += [(post,f'RES_TRIAL_{tid}_EXPECTANCY_ONSET'),(fb,f'RES_TRIAL_{tid}_FB_ONSET_SCORE_{score}'),(fb,f'OUTCOME {w}'),(fb,f'DBG_SCORE {tid} {score} {total}'),(it,'FB_OFFSET')]
            end=it+1200; l.update(iti=it/1000,itiEnd=end/1000,itiMiss=-1); logs.append(l)
            samples=np.zeros((51,5)); samples[:,0]=np.arange(51)*.01
            samples[:,1]=np.linspace(500,300 if choice else 700,51); samples[:,2]=np.linspace(416.6666667,500,51); samples[-1,3:]=1
            savemat(root/f'mouse_T{tid:03d}.mat',dict(mouse=dict(trial=tid,block=b,attempt=1,stimulus=stim/1000,response=resp/1000,rects=[[200,400,400,600],[600,400,800,600]],samples=samples)))
            msg += [(it,f'{prefix}_TRIAL_{tid}_ITI_ONSET'),(end,'ITI_OFFSET'),(end,'TRIAL_RESULT 0')]
            asc += [f'START {t-100} LEFT SAMPLES EVENTS','SAMPLES GAZE LEFT RATE 1000.00']
            asc.extend(f'MSG {ts} {m}' for ts,m in sorted(msg,key=lambda q:q[0]))
            if tid==1: asc += [f'SBLINK L {it+100}',f'EBLINK L {it+100} {it+199} 100']
            asc.extend(f'{ts} 500 500 '+('0' if tid==1 and it+100<=ts<=it+199 else str(250+ts%11/10)) for ts in range(t-100,end+100))
            asc.append(f'END {end+100} SAMPLES EVENTS')
        data[key]=np.array(beh); data['log'+str(b)]=np.array(logs,dtype=object)
        if not b%2: data['totalScore'+str(b//2)]=total
    data['plan']=plan
    data['mouseTrials']=np.array([readmat(root/f'mouse_T{i:03d}.mat')['mouse'] for i in range(1,N+1)],dtype=object)
    savemat(root/'behavior.mat',data)
    (root/'D1234567.asc').write_text('\n'.join(asc))

def main():
    c=loadconfig(HERE/'config.json')
    with TemporaryDirectory() as tmp:
        root=Path(tmp); session=root/'S01'; session.mkdir(); synthetic(session,True)
        asc=session/'D1234567.asc'; original=asc.read_text()
        # Extra calibration-only recording, same real sample time clock, not trial matched.
        asc.write_text("199.04 1 2 3 4\nSTART 1 LEFT SAMPLES EVENTS\nSAMPLES GAZE LEFT RATE 1000.00\n1 10 10 200\nEND 2 SAMPLES EVENTS\n"+original)
        manifest=root/'manifest.csv'
        row=dict(subject='S01',session=str(session),asc=str(asc),edf='',decision='include',eye_decision='include',mouse_decision='include')
        pd.DataFrame([row]).to_csv(manifest,index=False)
        dest=root/'output'; tabs=run(manifest,dest,c)
        a=pd.read_csv(dest/'analysis_ready.csv')
        assert len(a)==140 and a.behavior_include.sum()==140 and a.model_eligible.sum()==80
        assert a.mouse_include.sum()==140, a.loc[~a.mouse_include,['trial_id','mouse_reason']]
        assert a.pupil_primary_include.sum()==120, a.loc[a.feedback & ~a.pupil_primary_include,['trial_id']]
        assert a.blink_primary_include.sum()==120
        assert tabs['blink_events'].classification.tolist()==['probable_blink']
        assert tabs['eye_windows'].query("trial_id==1 and window=='iti'").blink_count.iloc[0]==1
        run(manifest,dest,c)
        assert pd.read_csv(dest/'session_status.csv').cached.all()
        # One malformed trial and one wrong outcome marker, other modalities unaffected.
        asc.write_text(original.replace('9900 500 500 250.0','9900 500',1).replace('DBG_CHOICE 11 0','DBG_CHOICE 11 1',1))
        tabs=run(manifest,dest,c)
        a=pd.read_csv(dest/'analysis_ready.csv')
        assert a.behavior_include.sum()==140 and a.mouse_include.sum()==140
        assert not a.loc[a.trial_id==11,'eye_matched'].iloc[0]
        assert a.pupil_primary_include.sum()==119
        # Eye missing entirely must preserve behavior.
        row['asc']=''; pd.DataFrame([row]).to_csv(manifest,index=False); run(manifest,dest,c)
        a=pd.read_csv(dest/'analysis_ready.csv'); assert a.behavior_include.sum()==140 and a.pupil_primary_include.sum()==0
        d=eligible(dest/'analysis_ready.csv'); assert stan_data(d,10)['nTrials']==80
        pars=np.tile([.6,.2,.2,.6,2,.5],(20,1,1))
        lat=replay(.3,d.reward.to_numpy(int),pars[:,0,:],10)
        assert np.allclose(lat['p_time'][:,0],.3)
        assert np.allclose(lat['choice_probability'][:,0],1/(1+np.exp(-2*np.log(.3/.7))))
        assert np.allclose(lat['p_post'][:,:-1],lat['p_time'][:,1:])
        export(d,pars,10,dest/'fake_fit',n_draws=3)
        meta=dest/'fake_fit'/'posterior_meta.json'; m=json.loads(meta.read_text()); m['fit_pass']=True; meta.write_text(json.dumps(m))
        aligned=align(dest/'analysis_ready.csv',dest/'fake_fit')
        assert aligned.w_time_mean.notna().sum()==80 and len(aligned)==140
        # Pure blink/unknown/missing/phase cut tests.
        rng=np.arange(1000); y=250+np.sin(rng/40); obs=np.ones(1000,bool)
        y[100:420]=0; masks,ev,gaps=clean_pupil(y,obs,[(100,420)],c,[500])
        assert ev[0]['classification']=='probable_blink' and masks['filled'][100:420].all()
        y=250+np.sin(rng/40); y[100:420]=0
        masks,ev,gaps=clean_pupil(y,obs,[],c,[500]); assert not masks['filled'][100:420].any()
        y=250+np.sin(rng/40); y[480:550]=0
        masks,ev,gaps=clean_pupil(y,obs,[(480,550)],c,[500]); assert not masks['filled'][480:550].any()
        y=250+np.sin(rng/40); y[100:700]=0
        masks,ev,gaps=clean_pupil(y,obs,[(100,700)],c,[500]); assert ev[0]['classification']=='tracking_loss' and not masks['filled'][100:700].any()
        y=250+np.sin(rng/40); obs[120:130]=False
        masks,ev,gaps=clean_pupil(y,obs,[],c,[500]); assert not masks['filled'][120:130].any()
    print('PASS: 140-trial synthetic pipeline, cache, modality isolation, posterior replay/join, blink/loss boundary checks')
if __name__=='__main__': main()
