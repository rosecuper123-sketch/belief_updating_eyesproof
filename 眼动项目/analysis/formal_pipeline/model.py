"""Fit original M3.1 (conflict block only), export true probabilities and posterior latents.
Requires cmdstanpy and installed CmdStan for fit; pure numpy replay can be tested independently.
"""
import argparse, hashlib, json
from pathlib import Path
import numpy as np
import pandas as pd
from scipy.special import expit, logit

HERE=Path(__file__).resolve().parent
PARAMS=['lr_pos1','lr_pos2','lr_neg1','lr_neg2','tau','theta']
KEY=['subject','trial_id']
def write(d,p): d.to_csv(p,index=False,encoding='utf-8-sig')
def eligible(path):
    d=pd.read_csv(path)
    d=d[(d.block_index==4)&d.model_eligible.eq(True)].copy().sort_values(['subject','trial_in_block'])
    if not len(d): raise ValueError('No complete eligible conflict behavior sessions')
    for s,g in d.groupby('subject'):
        if not np.array_equal(g.trial_in_block,np.arange(1,81)) or not np.array_equal(g.trial_id,np.arange(61,141)) or not g.choice.isin([0,1]).all() or not g.reward.isin([0,1]).all() or not 0<g.p0.iloc[0]<1 or g.p0.nunique()!=1:
            raise ValueError('Invalid model sequence '+s)
    return d
def digest(d):
    return hashlib.sha256(d[['subject','trial_id','choice','reward','p0']].to_csv(index=False,float_format='%.12g').encode()).hexdigest()
def stan_data(d,k):
    groups=list(d.groupby('subject',sort=True))
    return dict(nSubjects=len(groups),nTrials=80,choice=np.stack([g.choice.to_numpy(int) for _,g in groups],axis=1).tolist(),
                reward=np.stack([g.reward.to_numpy(int) for _,g in groups],axis=1).tolist(),
                mean_p=[[float(g.p0.iloc[0]) for _,g in groups]],k=k)
def replay(p0,rewards,params,k):
    """Exact Stan logit-space update; all arrays draw x trial. State before outcome at t."""
    p=np.asarray(params,float)
    if len(p.shape)!=2 or p.shape[1]!=6 or not np.isfinite(p).all() or np.any((p[:,:4]<0)|(p[:,:4]>1)) or np.any((p[:,4]<0)|(p[:,4]>3)) or np.any((p[:,5]<0)|(p[:,5]>60)): raise ValueError('Invalid original M3.1 parameter bounds')
    ap1,ap2,an1,an2,tau,theta=p.T
    z=np.full(len(p),logit(p0)); L=np.zeros(len(p)); D={}
    def store(**x):
        for name,v in x.items(): D.setdefault(name,[]).append(np.asarray(v).copy())
    for reward in rewards:
        belief=expit(z); w=expit(k*(L-theta))
        ap=(1-w)*ap1+w*ap2; an=(1-w)*an1+w*an2
        pe=reward-belief; alpha=ap if reward else an; update=alpha*pe
        post=expit(z+update)
        newL=L+np.log(.5/(p0 if reward else 1-p0))
        postw=expit(k*(newL-theta))
        prob=expit(tau*z)
        store(p_time=belief,L_time=L,w_time=w,lr_pos_time=ap,lr_neg_time=an,lr_asymmetry=ap-an,
              choice_probability=prob,choice_uncertainty=4*prob*(1-prob),signed_pe=pe,unsigned_pe=abs(pe),
              surprise=-np.log(np.maximum(1e-12,belief if reward else 1-belief)),alpha_used=alpha,
              belief_update=update,unsigned_update=abs(update),probability_update=post-belief,transition_proximity=4*w*(1-w),
              p_post=post,w_post=postw,delta_w=postw-w,L_post=newL)
        z=z+update; L=newL
    return {name:np.stack(v,axis=1) for name,v in D.items()}
def export(d,draws,k,out,seed=13283435,n_draws=30):
    out=Path(out); out.mkdir(parents=True,exist_ok=True)
    rng=np.random.default_rng(seed); group=list(d.groupby('subject',sort=True))
    if draws.ndim!=3 or draws.shape[1:]!=(len(group),6): raise ValueError('Expected draws x subjects x six parameters')
    chosen=np.sort(rng.choice(len(draws),min(n_draws,len(draws)),replace=False))
    summaries=[]; crossing=[]; par=[]; long=[]
    for j,(s,g) in enumerate(group):
        result=replay(g.p0.iloc[0],g.reward.astype(int),draws[:,j,:],k)
        rows=g[KEY+['trial_in_block','choice','reward','p0']].copy()
        for name,val in result.items():
            rows[name+'_mean']=val.mean(0); rows[name+'_q025'],rows[name+'_q975']=np.quantile(val,[.025,.975],axis=0)
        # gate crossing and asymmetry sign reversal differ; right censor non-crossers.
        gate=result['w_time']>=.5
        asym=result['lr_asymmetry']*(1 if g.p0.iloc[0]>.5 else -1)
        reverse=(asym<0)&(asym[:,[0]]>0)
        for kind,mat in [('gate_crossing',gate),('lr_reversal',reverse)]:
            idx=np.where(mat.any(1),mat.argmax(1)+1,np.nan); finite=idx[np.isfinite(idx)]
            crossing.append(dict(subject=s,event=kind,probability=mat.any(1).mean(),median=np.median(finite) if len(finite) else np.nan,
                                 q025=np.quantile(finite,.025) if len(finite) else np.nan,q975=np.quantile(finite,.975) if len(finite) else np.nan))
        for i,name in enumerate(PARAMS):
            v=draws[:,j,i]; par.append(dict(subject=s,parameter=name,mean=v.mean(),q025=np.quantile(v,.025),q975=np.quantile(v,.975)))
        for draw in chosen:
            f=g[KEY].copy(); f['draw']=int(draw)
            for name,val in result.items(): f[name]=val[draw]
            long.append(f)
        summaries.append(rows)
    write(pd.concat(summaries,ignore_index=True),out/'trial_latents.csv')
    write(pd.concat(long,ignore_index=True),out/'latent_draws_subset.csv')
    write(pd.DataFrame(crossing),out/'crossing_summary.csv')
    write(pd.DataFrame(par),out/'participant_parameters.csv')
    (out/'posterior_meta.json').write_text(json.dumps(dict(behavior_digest=digest(d),k=k,n_draws=len(draws),subjects=[s for s,_ in group],model_sha256=hashlib.sha256((HERE/'M3.1.stan').read_bytes()).hexdigest()),indent=2))
def align(ready,fitdir):
    ready=Path(ready); fitdir=Path(fitdir); d=eligible(ready)
    m=json.loads((fitdir/'posterior_meta.json').read_text())
    if m['behavior_digest']!=digest(d): raise ValueError('Posterior stale: cohort/behavior changed; refit before aligning')
    if not m.get('fit_pass',False): raise ValueError('Posterior diagnostics not passed; review fit before aligning')
    a=pd.read_csv(ready); lat=pd.read_csv(fitdir/'trial_latents.csv')
    if lat.duplicated(KEY).any() or set(map(tuple,lat[KEY].to_numpy()))!=set(map(tuple,d[KEY].to_numpy())): raise ValueError('Posterior trial key mismatch')
    a=a.merge(lat.drop(columns=['trial_in_block','choice','reward','p0']),on=KEY,how='left',validate='1:1')
    # Within-subject centering and subject means, computed on all eligible behavioral trials before physiology masking.
    for col in [x for x in lat if x.endswith('_mean')]:
        base=col[:-5]; a[base+'_btw']=a.groupby('subject')[col].transform('mean')
        a[base+'_cwc']=a[col]-a[base+'_btw']
    a['rt_cwc']=a.rt_sec-a.groupby(['subject','block_index']).rt_sec.transform('mean')
    write(a,fitdir/'analysis_with_latents.csv')
    b=a[a.model_eligible.eq(True)].groupby('trial_in_block').agg(observed_bet=('choice','mean'),predicted_bet=('choice_probability_mean','mean'),belief=('p_time_mean','mean'),gate=('w_time_mean','mean'),lr_positive=('lr_pos_time_mean','mean'),lr_negative=('lr_neg_time_mean','mean'),n=('subject','size')).reset_index()
    write(b,fitdir/'model_trajectory.csv')
    return a
def fit(ready,out,k,seed,smoke):
    from cmdstanpy import CmdStanModel
    d=eligible(ready); out=Path(out); out.mkdir(parents=True,exist_ok=True)
    # Never run a different cohort over old draws; use explicit output dir.
    if (out/'posterior_meta.json').exists(): (out/'posterior_meta.json').unlink()
    write(d[KEY+['trial_in_block','choice','reward','p0']],out/'model_input.csv')
    model=CmdStanModel(stan_file=str(HERE/'M3.1.stan'),cpp_options={'STAN_THREADS':True})
    result=model.sample(data=stan_data(d,k),chains=2 if smoke else 4,parallel_chains=2 if smoke else 4,threads_per_chain=1,
                        iter_warmup=150 if smoke else 2000,iter_sampling=150 if smoke else 2000,
                        seed=seed,adapt_delta=.95 if smoke else .98,max_treedepth=15,output_dir=str(out))
    summary=result.summary(); summary.to_csv(out/'stan_summary.csv')
    pars=summary.loc[~summary.index.str.contains(r'^(p_time|L_time|w_time|lr_pos_time|lr_neg_time|log_lik|y_pred|lp__)')]
    method=result.method_variables(); div=int(method['divergent__'].sum()); depth=int((method['treedepth__']>=15).sum())
    # Check original model's actual individual/group parameters, not binary replicated draws.
    rhat=float(pars.R_hat.max()); ess=float(pars.ESS_bulk.min())
    passed=not smoke and div==0 and depth==0 and np.isfinite(pars.R_hat).all() and np.isfinite(pars.ESS_bulk).all() and rhat<=1.01 and ess>=400
    (out/'diagnostics.txt').write_text(result.diagnose())
    draws=np.stack([result.stan_variable(p) for p in PARAMS],axis=-1)
    # Compare replay against the generated quantities of the actual Stan fit.
    g=d[d.subject==sorted(d.subject.unique())[0]]
    replayed=replay(g.p0.iloc[0],g.reward.astype(int),draws[:,0,:],k)
    for p in ['p_time','w_time','lr_pos_time','lr_neg_time']:
        if not np.allclose(replayed[p],result.stan_variable(p)[:,:,0],atol=2e-5): raise ValueError('Stan/replay mismatch '+p)
    export(d,draws,k,out,seed)
    meta=json.loads((out/'posterior_meta.json').read_text()); meta.update(fit_pass=bool(passed),smoke=smoke,divergences=div,treedepth_hits=depth,max_rhat=rhat,min_ess_bulk=ess,seed=seed)
    (out/'posterior_meta.json').write_text(json.dumps(meta,indent=2))
    if passed: align(ready,out)
    else: print('Fit NOT approved (including smoke); inspect posterior_meta.json and diagnostics.txt. No automatic confirmatory alignment.')
def main():
    p=argparse.ArgumentParser(); s=p.add_subparsers(dest='cmd',required=True)
    f=s.add_parser('fit'); f.add_argument('ready'); f.add_argument('out'); f.add_argument('--k',type=float,default=10); f.add_argument('--seed',type=int,default=13283435); f.add_argument('--smoke',action='store_true')
    a=s.add_parser('align'); a.add_argument('ready'); a.add_argument('fitdir')
    x=p.parse_args()
    if x.cmd=='fit': fit(x.ready,x.out,x.k,x.seed,x.smoke)
    else: align(x.ready,x.fitdir)
if __name__=='__main__': main()
