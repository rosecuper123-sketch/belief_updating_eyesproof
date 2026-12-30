"""Run real Python audit/recovery code on synthetic fault-injected records."""
from tempfile import TemporaryDirectory
from pathlib import Path
from scipy.io import savemat
import numpy as np
from test_debug_v3 import synthetic
from audit_debug_v3 import audit,readmat
from recover_v34 import inspect

def main():
    with TemporaryDirectory() as t:
        root=Path(t)/'v3_local'/'S01'; root.mkdir(parents=True); eye=Path(t)/'eyedata'; eye.mkdir()
        synthetic(root,True); (root/'D1234567.edf').rename(eye/'S01.edf')
        asc=eye/'S01.asc'; orig=(root/'D1234567.asc').read_text(); asc.write_text(orig)
        mat=readmat(root/'behavior.mat'); plan=mat['plan']; plan['acquisitionVersion']='3.4.1'
        savemat(root/'plan.mat',{'plan':plan})
        for b in range(1,5):
            for l in mat[f'log{b}']: l['eye_status']='eye_ok'
        savemat(root/'behavior.mat',mat)
        assert audit(root)=='PASS'
        print('V34 normal full behavior/eye/mouse audit: PASS')
        extra='\nSTART 5000 LEFT SAMPLES EVENTS\nSAMPLES GAZE LEFT RATE 1000.00\nMSG 5000 CALIBRATION_DIAGNOSTIC\n5000 500 500 250\n5001 500 500 250\nEND 5002 SAMPLES EVENTS\n'
        asc.write_text(extra+orig); assert audit(root)=='REVIEW'
        asc.write_text(extra.replace('CALIBRATION_DIAGNOSTIC','STIMULUS_ONSET')+orig); assert audit(root)=='FAIL'
        print('Extra closed calibration interval REVIEW; orphan stimulus interval FAIL: PASS')
        mat['log4'][40]['eye_status']='behavior_only'; savemat(root/'behavior.mat',mat)
        asc.write_text(orig); assert audit(root)=='FAIL'
        assert 'eye status behavior_only' in (root/'audit.md').read_text()
        assert 'Behavior rows: 140/140' in (root/'audit.md').read_text()
        print('Behavior-only never falsely certifies full eye data: PASS')
        # Actual journals: first 100 complete, #101 feedback shown but not complete.
        names=['nores1','haveres1','nores2','haveres2']
        for b,st in enumerate(plan['starts'],1):
            for j,row in enumerate(mat[names[b-1]]):
                tid=int(st)+j
                if tid>101: break
                log=mat[f'log{b}'][j]
                rec=dict(trial=tid,block=b,index=j+1,row=row,log=log,mouse=readmat(root/f'mouse_T{tid:03d}.mat')['mouse'],stage='complete' if tid<=100 else 'feedback',score=0,eye_status='eye_ok')
                savemat(root/f'trial_T{tid:03d}{"_pending" if tid==101 else ""}.mat',{'rec':rec})
        rows,issues=inspect(root); assert not issues and len(rows)==101 and sum(r['behavior_complete'] for r in rows)==100 and rows[-1]['eye_status']=='unverified'
        print('Crash at T101 feedback: 100 completed recoverable, T101 preserved but incomplete: PASS')
        p=root/'trial_T101_pending.mat'; r=readmat(p)['rec']; r['stage']='iti_done'; savemat(p,{'rec':r})
        rows,issues=inspect(root); assert not issues and sum(q['behavior_complete'] for q in rows)==101 and rows[-1]['eye_status']=='unverified'
        print('Crash during StopRecording: completed behavior recovered, eye closure unverified: PASS')
        # Simulate crash during replacement: earlier stage remains intact.
        r['stage']='choice'; savemat(root/'trial_T101_choice.mat',{'rec':r})
        r['stage']='iti_done'; savemat(root/'trial_T101_iti_done.mat',{'rec':r})
        p.unlink()
        rows,issues=inspect(root)
        assert not issues and rows[-1]['stage']=='iti_done' and rows[-1]['behavior_complete']
        print('Immutable stage files: latest valid stage recovered without mutable pending file: PASS')
        p=root/'trial_T101_iti_done.mat'
        r['row'][2]=1-r['row'][2]; savemat(p,{'rec':r}); rows,issues=inspect(root); assert issues and len(rows)==100
        print('Corrupt/replayed outcome rejected: PASS')
    print('V3.4 offline fault tests PASS (no MATLAB/real device execution).')
if __name__=='__main__': main()
