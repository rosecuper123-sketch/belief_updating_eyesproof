"""Paired V3 strict / V3.1 device-first comparison on legacy 60-trial conflict blocks."""
import argparse
from pathlib import Path
import pandas as pd
from run_v3 import analyze

PILOT = 'S11 S22 S24 S27 S28 S29 S30 S31 S32 S33'.split()


def compare(folder,mono_eye=None):
    keys = ['subject','trial_id','trial_in_block']
    joined = None
    for rule in ('strict','device'):
        result = analyze(folder, pilot=True, rule=rule, mono_eye=mono_eye)
        cols = ['mid80_retained','trial_raw_valid','trial_usable','trial_probable_blink','trial_possible_blink',
                'mid_usable','mid_interpolated','feedback_base_usable','primary_usable']
        frame = result.set_index(keys)[cols].copy()
        for win in ('mid','feedback'):
            frame[win+'_retained'] = result.set_index(keys)[win+'_delta'].notna().astype(int)
        frame = frame.add_prefix(rule+'_')
        if joined is None:
            joined = frame
        else:
            if not joined.index.equals(frame.index):
                raise ValueError('Unpaired trials')
            joined = joined.join(frame,validate='one_to_one')
    if not joined.strict_trial_raw_valid.equals(joined.device_trial_raw_valid):
        raise ValueError('Raw coverage changed')
    for window in ['mid','feedback','mid80']:
        change = joined['device_'+window+'_retained'] - joined['strict_'+window+'_retained']
        joined[window+'_gained'] = (change>0).astype(int)
        joined[window+'_lost'] = (change<0).astype(int)
    return joined.reset_index()


if __name__=='__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('derivatives',type=Path)
    parser.add_argument('--subjects',nargs='+',default=PILOT)
    parser.add_argument('--mono-eye',choices=['left','right'])
    args = parser.parse_args()
    if len(set(args.subjects))!=len(args.subjects):
        parser.error('Duplicate subjects')
    rows = pd.concat([compare(args.derivatives/s,args.mono_eye) for s in args.subjects],ignore_index=True)
    out=args.derivatives/'pilot_v31_comparison'
    out.mkdir(exist_ok=True)
    rows.to_csv(out/'paired.csv',index=False)
    rates=rows.drop(columns=['trial_id','trial_in_block']).groupby('subject').mean()
    rates.loc['mean']=rates.mean()
    rates.to_csv(out/'rates.csv')
    print(len(rows),'paired trials')
    print(rates.filter(regex='mid.*(retained|gained|lost)').to_string())
