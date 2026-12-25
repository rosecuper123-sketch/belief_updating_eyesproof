"""No hardware required. Python synthetic fixture, not a MATLAB RNG emulator."""
from tempfile import TemporaryDirectory
from pathlib import Path
import subprocess
import sys
import numpy as np
import pandas as pd
from scipy.io import savemat
from run_v3 import process, analyze


def test_limits():
    for n in [150,151,250,400,401]:
        raw=np.full(1300,1000.)
        raw[299]=raw[300+n]=940
        raw[300:300+n]=0
        lost=np.zeros(1300,bool)
        ev=[(300,300+n,'L')]*2+[(300,300+n,'R')]
        def run(events,cuts=()):
            return process(raw,np.ones(1300,bool),lost,events,'left',cuts)
        assert run([])[2].sum()==(n if n<=150 else 0)
        assert run(ev)[2].sum()==(n+100 if n<=400 else 0)
        assert len(run(ev)[4])==1
        assert not run(ev,[305])[2].any()
        lost[310]=True
        assert not run(ev)[2].any()
        assert np.isnan(run(ev)[3][310])


def test_device():
    x=np.full(1500,1000.)
    x[500:550]=0
    observed=np.ones(len(x),bool)
    lost=~observed
    def classify(eye='L',rule='device'):
        return process(x,observed,lost,[(450,650,eye)],'left',[],rule=rule)
    assert classify()[4][0][2]=='probable_blink'
    assert classify(rule='strict')[4][0][2]=='possible_blink'
    assert classify('unknown')[4][0][2]=='possible_blink'
    assert not classify('R')[4]
    x[449]=0  # mixed gap must not borrow the 500 ms threshold
    assert not classify()[2].any()
    x[:]=1000
    assert classify()[4][0][2]=='possible_blink'
    observed[530]=False
    assert classify()[4][0][2]=='tracking_loss'
    assert not classify()[2].any()


def test_flow():
    rng=np.random.default_rng(128)
    wins=np.full(140,np.nan)
    mat={'plan':dict(subject=7,version=3,win=wins)}
    samples=[]; trials=[]; events=[]
    tid=0; t=0
    for b,(name,n,q) in enumerate(zip(('nores1','haveres1','nores2','haveres2'),
                                       (10,40,10,80),(0,14,0,12)),1):
        if q:
            for a in range(tid,tid+n,20):
                wins[a:a+20]=rng.permutation(20)<q
                assert wins[a:a+20].sum()==q
        behavior=[]
        for j in range(n):
            win=wins[tid]; tid+=1
            choice=int(rng.random()<.5)
            rt=int(rng.integers(350,1550))
            behavior.append([choice,rt/1000]+([win,choice*(2*win-1)] if q else []))
            onset=t+1000
            press=onset+rt
            f=press+int(rng.integers(800,1201)) if q else np.nan
            iti=f+2000 if q else press+1000
            end=iti+int(rng.integers(1000,1501))
            row=dict(trial_start_time=t,trial_end_time=end,trial_id=tid,block_index=b,
                     recorded_eye='left',trial_in_block=j+1,task_version=3,result_code=0,
                     stimulus_onset_time=onset,response_made_time=press,outcome=win,
                     feedback_onset_time=f,iti_onset_time=iti,expectancy_onset_time=press)
            if tid==61:
                trials.append(dict(row,result_code=1))
            trials.append(row)
            time=np.arange(t,end)
            x=1000+5*np.sin(time/100)
            if q and j%4==0:
                k=f+750-t
                x[k:k+250]=0
                x[k-5:k]=x[k+250:k+255]=940
                events.extend([(t+k,t+k+249,'L')]*2)
            if j%4==1:
                x[620:800]=0
                events.append((t+620,t+799,'L'))
            if j%4==2:
                x[650:720]=0
            keep=time!=t+680 if j%4==3 else np.ones(len(time),bool)
            if tid==2:
                keep &= time < iti
            samples.append(pd.DataFrame(dict(time=time[keep],pupil_size_raw=x[keep])))
            t=end+200
        mat[name]=np.array(behavior)
    with TemporaryDirectory() as d:
        sub=Path(d)/'S07'; sub.mkdir()
        savemat(sub/'behavior.mat',mat)
        for name,df in [('trial_summary',pd.DataFrame(trials)),('pupil_samples',pd.concat(samples)),
                        ('blink_events',pd.DataFrame(events,columns=['blink_start_time','blink_end_time','event_eye']))]:
            df.to_csv(sub/f'S07_{name}.csv',index=False)
        a,b=[analyze(sub,sub/'behavior.mat',limit=m) for m in (300,500)]
        assert len(b)==140 and (b.block_index==4).sum()==80
        assert np.isnan(b.iti_probable_blink.iloc[1])
        assert b.iti_coverage.iloc[1]==0
        assert b.trial_probable_blink.sum()==66
        assert b.trial_possible_blink.sum()==0
        assert b.primary_mean.count()==120
        assert a.trial_raw_valid.equals(b.trial_raw_valid)
        assert (b.trial_usable>=a.trial_usable).all()
        assert (b.trial_usable>a.trial_usable).sum()==30
        assert not b.loc[b.trial_id<=10,'feedback_delta'].notna().any()
        for z in (a,b):
            print(len(z),z.trial_raw_valid.mean(),z.trial_usable.mean(),z.primary_usable.mean(),
                  z.primary_mean.count(),z.feedback_delta.count())
        subprocess.run([sys.executable,str(Path(__file__).with_name('run_pipeline.py')),
                        '--subject','S07','--derivatives-dir',str(sub.parent),'--skip-conversion',
                        '--v3-mat',str(sub/'behavior.mat')],check=True)
        assert len(pd.read_csv(sub/'v31_device_pad50_limit500'/'conflict.csv'))==80
        strict=analyze(sub,sub/'behavior.mat',rule='strict')
        assert strict.trial_probable_blink.sum()==30
        assert strict.trial_possible_blink.sum()==36
        assert strict.trial_raw_valid.equals(b.trial_raw_valid)
        assert (b.trial_usable>strict.trial_usable).sum()==36
        print('strict/device',strict.trial_usable.mean(),b.trial_usable.mean())
        bad=pd.read_csv(sub/'S07_trial_summary.csv')
        bad.loc[10,'outcome']=1-bad.loc[10,'outcome']
        bad.to_csv(sub/'S07_trial_summary.csv',index=False)
        try:
            analyze(sub,sub/'behavior.mat')
        except ValueError as err:
            assert 'Feedback mismatch' in str(err)
        else:
            raise AssertionError('Corrupt outcome accepted')
        # Legacy exports have one channel, ITI coincident with end, 60 conflict trials.
        legacy=bad.query('block_index==4 and result_code==0 and trial_in_block<=60').copy()
        legacy['global_trial_id']=legacy.trial_id
        legacy['recorded_eye']='mono'
        legacy['trial_end_time']=legacy.iti_onset_time
        legacy.drop(columns=['task_version','result_code']).to_csv(sub/'S07_trial_summary.csv',index=False)
        from compare_pilot import compare
        paired=compare(sub)
        assert len(paired)==60
        assert paired.device_trial_probable_blink.sum()==30
        assert paired.strict_trial_probable_blink.sum()==15
        print(paired.filter(regex="mid_retained").sum())
        assert paired.device_mid_retained.sum()==paired.strict_mid_retained.sum()==45
        print('pilot', paired.filter(regex='trial_usable|trial_probable_blink|mid_retained').mean())
        pd.DataFrame(events+[(0,5,'R')],columns=['blink_start_time','blink_end_time','event_eye']).to_csv(
            sub/'S07_blink_events.csv',index=False)
        try:
            compare(sub)
        except ValueError as err:
            assert 'Both blink sides' in str(err)
        else:
            raise AssertionError('Mixed eyes accepted')


if __name__=='__main__':
    test_device()
    test_limits()
    test_flow()
    print('PASS')
