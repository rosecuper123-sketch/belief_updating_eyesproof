"""Inspect V3.4 trial journals independently of MATLAB; never modify acquisition files."""
import argparse
import csv
from pathlib import Path
from scipy.io import loadmat
import numpy as np

def inspect(root):
    root=Path(root)
    plan=loadmat(root/'plan.mat',simplify_cells=True)['plan']
    counts=np.asarray(plan['counts']).ravel().astype(int)
    starts=np.asarray(plan['starts']).ravel().astype(int)
    win=np.asarray(plan['win']).ravel()
    rows=[]; issues=[]
    for tid in range(1,sum(counts)+1):
        done=root/f'trial_T{tid:03d}.mat'; pending=root/f'trial_T{tid:03d}_pending.mat'
        candidates=[done]+[root/f'trial_T{tid:03d}_{stage}.mat' for stage in ('iti_done','feedback','choice')]+[pending]
        file=next((p for p in candidates if p.exists()),None)
        if file is None: continue
        try:
            d=loadmat(file,simplify_cells=True)['rec']; b=int(d['block'])
            stage=str(d['stage']); row=np.asarray(d['row']).ravel()
            if int(d['trial'])!=tid or b not in (1,2,3,4) or not starts[b-1]<=tid<starts[b-1]+counts[b-1] or int(d['index'])!=tid-starts[b-1]+1:
                raise ValueError('Trial identity or block mapping mismatch')
            if (done==file)!=(stage=='complete') or stage not in ('choice','feedback','iti_done','complete') or (file not in (done,pending) and file.name!=f'trial_T{tid:03d}_{stage}.mat'):
                raise ValueError('Stage/file mismatch')
            if len(row)!=(4 if b%2==0 else 2) or row[0] not in (0,1) or not np.isfinite(row[1]) or row[1]<=0:
                raise ValueError('Invalid behavior')
            if b%2==0 and (row[2]!=win[tid-1] or row[3]!=row[0]*(2*row[2]-1)):
                raise ValueError('Outcome/score mismatch')
            mouse=d['mouse']; samples=np.atleast_2d(mouse['samples'])
            if int(mouse['trial'])!=tid or samples.shape[1]!=5 or not np.isfinite(samples).all() or np.any(np.diff(samples[:,0])<0):
                raise ValueError('Invalid mouse data')
            rows.append(dict(trial=tid,block=b,stage=stage,choice=int(row[0]),rt_s=float(row[1]),win=float(row[2]) if b%2==0 else '',score=float(row[3]) if b%2==0 else '',eye_status=str(d['eye_status']) if stage=='complete' else 'unverified',behavior_complete=stage in ('complete','iti_done'),feedback_exposure_uncertain=b%2==0 and stage=='choice'))
        except Exception as exc:
            issues.append(f'{file.name}: {exc}')
    complete=[r['trial'] for r in rows if r['stage']=='complete']
    if complete!=list(range(1,len(complete)+1)):
        issues.append('Completed journal IDs are not a contiguous prefix; never auto-resume')
    return rows,issues

def main():
    p=argparse.ArgumentParser(); p.add_argument('session',type=Path); a=p.parse_args()
    rows,issues=inspect(a.session)
    output=a.session/'recovered_trials.csv'
    fields=['trial','block','stage','choice','rt_s','win','score','eye_status','behavior_complete','feedback_exposure_uncertain']
    with output.open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.DictWriter(f,fieldnames=fields); w.writeheader(); w.writerows(rows)
    print(f'{len(rows)} journal rows, {sum(r["behavior_complete"] for r in rows)} behavior-complete. Eye validity must also be checked in ASC.')
    for e in issues: print('ERROR:', e)
    return int(bool(issues))
if __name__=='__main__': raise SystemExit(main())
