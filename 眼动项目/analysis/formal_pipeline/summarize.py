"""Analysis-ready tables, QC profiles, paired behavioral summaries and descriptive curves."""
from pathlib import Path
import numpy as np
import pandas as pd
from scipy.stats import ttest_1samp
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

def write(d,p): d.to_csv(p,index=False,encoding='utf-8-sig')

def summarize(tables,out,c):
    b=tables['behavior'].copy(); eye=tables.get('eye_windows',pd.DataFrame()); mouse=tables.get('mouse',pd.DataFrame())
    key=['subject','trial_id']; assert not b.duplicated(key).any()
    a=b.copy()
    if len(eye):
        assert not eye.duplicated(key+['window']).any()
        fields=['pupil_include','pupil_valid80','blink_include','pupil_mean','raw_valid','coverage','usable','interpolated','blink_count','blink_exposure_ms','blink_rate_min','tracking_loss_ms','possible_blinks','flatline_review','gaze_valid','gaze_sd_px']
        wide=eye.pivot(index=key,columns='window',values=[f for f in fields if f in eye])
        wide.columns=[f'{window}_{field}' for field,window in wide.columns]
        a=a.merge(wide.reset_index(),on=key,how='left',validate='1:1')
        et=tables['eye_trial'].drop(columns=['block_index','trial_in_block'],errors='ignore')
        a=a.merge(et,on=key,how='left',validate='1:1')
    if len(mouse): a=a.merge(mouse.drop(columns=['block_index','trial_in_block']),on=key,how='left',validate='1:1')
    def col(name,default=np.nan): return a[name] if name in a else pd.Series(default,index=a.index)
    def flag(name): return col(name,False).eq(True)
    for phase,base in [('decision','decision_base'),('feedback_primary','feedback_base'),('feedback_early','feedback_base'),('feedback_late','feedback_base')]:
        usable=flag(phase+'_pupil_include')&flag(base+'_pupil_include')
        x=pd.to_numeric(col(phase+'_pupil_mean'),errors='coerce'); y=pd.to_numeric(col(base+'_pupil_mean'),errors='coerce')
        a[phase+'_delta']=(x-y).where(usable)
        a[phase+'_pct']=(100*(x-y)/y).where(usable&(y>0))
        a[phase+'_pair_valid']=usable&(y>0)
    a['feedback_pair80']=a.feedback_primary_pair_valid&flag('feedback_primary_pupil_valid80')&flag('feedback_base_pupil_valid80')
    a['feedback_blink_count']=pd.to_numeric(col('feedback_blink_count'),errors='coerce').where(flag('feedback_blink_include'))
    a['feedback_blink_rate_min']=pd.to_numeric(col('feedback_blink_rate_min'),errors='coerce').where(flag('feedback_blink_include'))
    a['feedback_blink_exposure_sec']=pd.to_numeric(col('feedback_blink_exposure_ms'),errors='coerce').where(flag('feedback_blink_include'))/1000
    a['mouse_include']=flag('mouse_include')
    # Per-epoch baseline standardized using only valid baselines; never pool distinct tracking eyes/settings.
    a['baseline_z_epoch']=np.nan
    if 'eye' in a and 'baseline_pupil_mean' in a:
        for _,g in a[flag('baseline_pupil_include')].groupby(['subject','eye','calibration_epoch','settings_signature'],dropna=False):
            v=pd.to_numeric(g.baseline_pupil_mean,errors='coerce')
            if len(v)>=5 and v.std()>0: a.loc[g.index,'baseline_z_epoch']=(v-v.mean())/v.std()
    qc=[]
    for (s,block),g in a.groupby(['subject','block_index']):
        qc.append(dict(subject=s,block_index=block,n_expected=len(g),n_behavior=int(g.behavior_include.sum()),
                       n_pupil_feedback=int(g.feedback_primary_pair_valid.sum()),n_blink_feedback=int(g.feedback_blink_count.notna().sum()),
                       n_mouse=int(g.mouse_include.sum()),n_decision=int(g.decision_pair_valid.sum())))
    q=pd.DataFrame(qc)
    for mode in ['pupil_feedback','blink_feedback','mouse','decision']:
        q[mode+'_subject_pass']=q['n_'+mode]>=np.ceil(q.n_expected*c['min_trials_subject_fraction'])
        a=a.merge(q[['subject','block_index',mode+'_subject_pass']],on=['subject','block_index'],how='left',validate='m:1')
    a['pupil_primary_include']=a.feedback_primary_pair_valid&a.pupil_feedback_subject_pass
    a['blink_primary_include']=a.feedback_blink_count.notna()&a.blink_feedback_subject_pass
    a['mouse_primary_include']=a.mouse_include&a.mouse_subject_pass
    a['rt_ms']=a.rt_sec*1000
    a['trial_cwc']=(a.trial_in_block-(a.groupby('block_index').trial_in_block.transform('max')+1)/2)
    # Complete behavior not dependent on any physiological QC. No partial conflict sequence in M3.1.
    a['model_eligible']=False
    for s,g in a[a.block_index==4].groupby('subject'):
        ok=len(g)==80 and g.behavior_include.all() and g.p0.nunique()==1 and 0<g.p0.iloc[0]<1
        if ok: a.loc[g.index,'model_eligible']=True
    write(a,out/'analysis_ready.csv'); write(q,out/'subject_qc.csv')
    if len(eye):
        qcphase=eye.groupby(['subject','block_index','window'],dropna=False).agg(
            n_windows=('trial_id','size'),raw_valid_mean=('raw_valid','mean'),usable_mean=('usable','mean'),
            pupil_pass=('pupil_include','sum'),blink_pass=('blink_include','sum')).reset_index()
        write(qcphase,out/'phase_qc.csv')
    else: (out/'phase_qc.csv').unlink(missing_ok=True)
    bb=a[a.behavior_include].copy()
    # Paired first vs last 10 within conflict block, no outcome-based exclusion.
    paired=[]
    for s,g in bb[bb.block_index==4].groupby('subject'):
        first=g[g.trial_in_block<=10]; last=g[g.trial_in_block>=71]
        if len(first)==len(last)==10:
            p,q1=first.choice.mean(),last.choice.mean()
            optimal=int(g.actual.iloc[0]>.5) if g.actual.iloc[0]!=.5 else np.nan
            paired.append(dict(subject=s,first10=p,last10=q1,change=q1-p,change_distance50=abs(q1-.5)-abs(p-.5),
                               change_distance_optimal=abs(q1-optimal)-abs(p-optimal)))
    pair=pd.DataFrame(paired,columns=['subject','first10','last10','change','change_distance50','change_distance_optimal'])
    write(pair,out/'behavior_first_last.csv')
    rng=np.random.default_rng(c['seed']); stats=[]
    for name in ['change','change_distance50','change_distance_optimal']:
        v=pair[name].dropna().to_numpy()
        if len(v)>=2:
            ci=np.quantile(rng.choice(v,(2000,len(v)),replace=True).mean(1),[.025,.975])
            p=ttest_1samp(v,0).pvalue if v.std()>0 else np.nan
            stats.append(dict(metric=name,n=len(v),mean=v.mean(),ci_low=ci[0],ci_high=ci[1],paired_t_p=p))
    write(pd.DataFrame(stats,columns=['metric','n','mean','ci_low','ci_high','paired_t_p']),out/'behavior_tests.csv')
    es=tables.get('estimation',pd.DataFrame())
    if len(es):
        ep=es[es.decision=='include'].pivot(index='subject',columns='measurement',values='point')
        result=pd.DataFrame({'pre1':ep.get(1),'post1':ep.get(2),'pre2':ep.get(3),'post2':ep.get(4)})
        result['change1']=result.post1-result.pre1; result['change2']=result.post2-result.pre2
        write(result.reset_index(),out/'belief_prepost.csv')
    # Show cohort retention per trial and bootstrap across people, not pooled sample rows.
    curves=[]
    for block,g in a.groupby('block_index'):
        for metric,valid in [('choice','behavior_include'),('rt_sec','behavior_include'),('feedback_primary_pct','pupil_primary_include'),
                             ('feedback_blink_rate_min','blink_primary_include'),('mouse_opposite_excursion','mouse_primary_include')]:
            if metric not in g: continue
            for t,x in g[g[valid]].groupby('trial_in_block'):
                v=pd.to_numeric(x[metric],errors='coerce').dropna().to_numpy()
                if not len(v): continue
                ci=np.quantile(rng.choice(v,(1000,len(v)),replace=True).mean(1),[.025,.975]) if len(v)>1 else [np.nan,np.nan]
                curves.append(dict(block_index=block,trial_in_block=t,metric=metric,n=len(v),mean=v.mean(),ci_low=ci[0],ci_high=ci[1]))
    d=pd.DataFrame(curves,columns=['block_index','trial_in_block','metric','n','mean','ci_low','ci_high'])
    write(d,out/'trajectories.csv')
    fig,axs=plt.subplots(2,2,figsize=(11,7))
    for ax,m in zip(axs.flat,['choice','feedback_primary_pct','feedback_blink_rate_min','mouse_opposite_excursion']):
        for block,g in d[d.metric==m].groupby('block_index'):
            x=g.trial_in_block.to_numpy(float); ax.plot(x,g['mean'].to_numpy(float),label=f'B{block}')
            ax.fill_between(x,g.ci_low.to_numpy(float),g.ci_high.to_numpy(float),alpha=.12)
        ax.set_title(m); ax.set_xlabel('Trial within block')
        if ax.lines: ax.legend()
    fig.tight_layout(); fig.savefig(out/'trajectories.png',dpi=150); plt.close(fig)
    # Event-aligned pupil and mouse curves: aggregate within subject first, then across subjects.
    for name,axis,metric,include in [('pupil_curve','time_ms','pct','pupil_primary_include'),('mouse_curve','t_norm','bet_x','mouse_primary_include')]:
        f=tables.get(name,pd.DataFrame())
        dest=out/(name+'_summary.csv')
        if not len(f): dest.unlink(missing_ok=True); continue
        f=f.merge(a[key+[include,'reward','choice','prior_consistent']],on=key,how='left',validate='m:1',suffixes=('','_behavior'))
        f=f[f[include]&f[metric].notna()]
        if name=='pupil_curve': f=f[f.valid]
        factors=['block_index','reward',axis] if name=='pupil_curve' else ['block_index','choice',axis]
        m=f.groupby(['subject']+factors,dropna=False)[metric].mean().reset_index()
        result=m.groupby(factors,dropna=False)[metric].agg(['mean','count','std']).reset_index()
        write(result,dest)
    # Duplicate random seeds / full outcome sequence are warnings, not automatic deletion.
    seq=[]
    for s,g in a.groupby('subject'):
        seq.append(dict(subject=s,outcome_seed=g.outcome_seed.iloc[0],timing_seed=g.timing_seed.iloc[0],
                        sequence=''.join(str(int(v)) for v in g.planned_reward.dropna())))
    s=pd.DataFrame(seq); s['duplicate_sequence']=s.sequence.duplicated(keep=False); s['duplicate_outcome_seed']=s.outcome_seed.duplicated(keep=False)
    s['duplicate_timing_seed']=s.timing_seed.duplicated(keep=False)
    write(s.drop(columns='sequence'),out/'sequence_qc.csv')
