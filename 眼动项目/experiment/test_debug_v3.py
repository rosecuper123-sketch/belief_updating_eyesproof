"""Synthetic test only: no EyeLink, no MATLAB execution."""
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from scipy.io import savemat
from audit_debug_v3 import audit
def synthetic(root,full=False):
    n=[2,20,2,20]; starts=[1,3,23,25]; N=44; win=np.full(N,np.nan); ex=np.full(N,np.nan); iti=np.full(N,1.2)
    win[2:22]=[1]*14+[0]*6; win[24:44]=[1]*12+[0]*8; ex[2:22]=1; ex[24:44]=1
    if full:
        n=[10,40,10,80]; starts=[1,11,51,61]; N=140
        win=np.full(N,np.nan); ex=np.full(N,np.nan); iti=np.full(N,1.2)
        win[10:50]=([1]*14+[0]*6)*2; win[60:]=([1]*12+[0]*8)*4
        ex[np.isfinite(win)]=1
    plan=dict(subject=1,acquisitionVersion='3.3',counts=n,starts=starts,win=win,expect=ex,iti=iti,outcomeSeed=1,timingSeed=2,baseline=.6,feedback=2,simulated=0)
    savemat(root/'plan.mat',{'plan':plan})
    savemat(root/'debug_config.mat',{'cfg':dict(profile='formal' if full else 'timing',sizeMode='full' if full else 'quick',fontName='SimSun',edfName='S01.edf' if full else 'D1234567.edf')})
    savemat(root/'display.mat',{'frameInterval':1/60,'screenX':1000,'screenY':1000})
    (root/'D1234567.edf').write_bytes(b'synthetic only')
    data={'estimation':{**{f'point{k}':50 for k in range(1,5)},**{f'range{k}':[40,60] for k in range(1,5)}}}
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
            samples[:,1]=np.linspace(500,300 if choice else 700,51); samples[:,2]=500; samples[-1,3:]=1
            savemat(root/f'mouse_T{tid:03d}.mat',dict(mouse=dict(trial=tid,block=b,attempt=1,stimulus=stim/1000,response=resp/1000,rects=[[200,400,400,600],[600,400,800,600]],samples=samples)))
            msg += [(it,f'{prefix}_TRIAL_{tid}_ITI_ONSET'),(end,'ITI_OFFSET'),(end,'TRIAL_RESULT 0')]
            asc += [f'START {t-100} LEFT SAMPLES EVENTS','SAMPLES GAZE LEFT RATE 1000.00']
            asc.extend(f'MSG {ts} {m}' for ts,m in sorted(msg,key=lambda q:q[0]))
            if tid==1: asc += [f'SBLINK L {it+100}',f'EBLINK L {it+100} {it+199} 100']
            asc.extend(f'{ts} 500 500 '+('0' if tid==1 and it+100<=ts<=it+199 else '250') for ts in range(t-100,end+100))
            asc.append(f'END {end+100} SAMPLES EVENTS')
        data[key]=np.array(beh); data['log'+str(b)]=np.array(logs,dtype=object)
        if not b%2: data['totalScore'+str(b//2)]=total
    from audit_debug_v3 import readmat
    data['plan']=plan
    data['mouseTrials']=np.array([readmat(root/f'mouse_T{i:03d}.mat')['mouse'] for i in range(1,N+1)],dtype=object)
    savemat(root/'behavior.mat',data)
    (root/'D1234567.asc').write_text('\n'.join(asc))
def main():
    with TemporaryDirectory() as folder:
        root=Path(folder); synthetic(root)
        assert audit(root)=='PASS', (root/'audit.md').read_text()
        assert 'unknown_invalid_pupil_samples' in (root/'segment_audit.csv').read_text()
        asc=root/'D1234567.asc'; orig=asc.read_text()
        asc.write_text(orig.replace('DBG_CHOICE 1 0','DBG_CHOICE 1 1',1))
        assert audit(root)=='FAIL'
        asc.write_text(orig.replace('TRIAL_RESULT 0','TRIAL_RESULT 1',1))
        assert audit(root)=='FAIL'
        asc.write_text(orig)
        mouse=root/'mouse_T001.mat'; backup=mouse.read_bytes(); mouse.unlink()
        assert audit(root)=='FAIL'
        mouse.write_bytes(backup)
        asc.unlink(); assert audit(root).startswith('INCOMPLETE')
    with TemporaryDirectory() as folder:
        from audit_debug_v3 import readmat
        import xml.etree.ElementTree as ET
        root=Path(folder)/'v3_local'/'S01'; root.mkdir(parents=True)
        eye=Path(folder)/'eyedata'; eye.mkdir()
        synthetic(root,True)
        (root/'D1234567.edf').rename(eye/'S01.edf')
        asc=eye/'S01.asc'
        orig=(root/'D1234567.asc').read_text()
        asc.write_text('199.04 1 2 3 4\n'+orig.replace('\nSTART','\n199.04 1 2 3 4\nSTART'))
        assert audit(root)=='PASS',(root/'audit.md').read_text()
        ET.parse(root/'mouse_preview.svg')
        mouse=root/'mouse_T140.mat'; raw=mouse.read_bytes()
        for case in ('right','drag','reverse','mismatch'):
            v=readmat(mouse); x=v['mouse']['samples']
            if case=='right': x[-1,3]=0
            if case=='drag': x[-2,3:]=1
            if case=='reverse': x[20,0]=.1
            if case=='mismatch': x[20,1]+=1
            savemat(mouse,{'mouse':v['mouse']})
            assert audit(root)=='FAIL'
            assert ('mouseTrials mismatch' if case=='mismatch' else 'RT/order' if case=='reverse' else 'expected new left click') in (root/'audit.md').read_text()
            mouse.write_bytes(raw)
        asc.write_text(orig.replace('9900 500 500 250','9900 500',1))
        assert audit(root)=='FAIL' and 'layout' in (root/'audit.md').read_text()
        asc.write_text(orig.replace('9901 500 500 250','9899 500 500 250',1))
        assert audit(root)=='FAIL' and 'out of order' in (root/'audit.md').read_text()
    print('Full formal synthetic audit and fault injection passed')
    print('Synthetic audit: PASS (complete session, injected choice mismatch, missing successful trial, missing ASC)')
if __name__=='__main__': main()
