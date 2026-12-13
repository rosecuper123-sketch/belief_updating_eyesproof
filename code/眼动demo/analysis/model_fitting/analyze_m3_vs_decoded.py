"""Analyze M3-fitted learning-rate trajectory vs network-decoded learning-rate trajectory.

Component 4 of 2026-08-25-m3-nn-fitting-design.md (analysis A, the "homology" check).
Three scale-invariant metrics (decoded RW alpha and M3 lr live on different scales):
  1. cross-block Spearman correlation (lr_pos vs alpha_pos, lr_neg vs alpha_neg)
  2. normalized RMSE (z-scored trajectories)
  3. asymmetry sign agreement (sign(lr_pos-lr_neg) vs sign(alpha_pos-alpha_neg) per block)

Usage:
    python analyze_m3_vs_decoded.py --m3 <m3_block_csv> --decoded <decoded_block_csv> \
        --model one_shot__lossA --group mac1A --version all
"""

from __future__ import annotations

import argparse

import numpy as np
import pandas as pd
from scipy import stats


def _zscore(x: np.ndarray) -> np.ndarray:
    x = np.asarray(x, dtype=float)
    sd = x.std()
    return (x - x.mean()) / sd if sd > 1e-12 else np.zeros_like(x)


def analyze(m3: pd.DataFrame, decoded: pd.DataFrame, *, model: str, group: str, version: str) -> dict:
    d = decoded[(decoded["model_type"] == model) & (decoded["group"] == group)
                & (decoded["version"] == version)]

    m3_pos = m3.groupby("block")["lr_pos"].mean().to_numpy()
    m3_neg = m3.groupby("block")["lr_neg"].mean().to_numpy()
    d_pos = d.groupby("block")["alpha_pos"].mean().to_numpy()
    d_neg = d.groupby("block")["alpha_neg"].mean().to_numpy()

    rho_pos = stats.spearmanr(m3_pos, d_pos).statistic
    rho_neg = stats.spearmanr(m3_neg, d_neg).statistic
    rmse_pos = float(np.sqrt(np.mean((_zscore(m3_pos) - _zscore(d_pos)) ** 2)))
    rmse_neg = float(np.sqrt(np.mean((_zscore(m3_neg) - _zscore(d_neg)) ** 2)))

    m3_delta = m3_pos - m3_neg
    d_delta = d_pos - d_neg
    sign_agree = float(np.mean(np.sign(m3_delta) == np.sign(d_delta)))

    # per-subject correlation (subject k = network k, aligned by seed index)
    m3_by_subj = m3.pivot(index="subject_index", columns="block", values=["lr_pos", "lr_neg"])
    d_by_seed = d.pivot(index="seed", columns="block", values=["alpha_pos", "alpha_neg"])
    per_subj_rho = []
    for s in range(m3_by_subj.shape[0]):
        mp = m3_by_subj["lr_pos"].iloc[s].to_numpy()
        ap = d_by_seed["alpha_pos"].iloc[s].to_numpy()
        per_subj_rho.append(stats.spearmanr(mp, ap).statistic)

    return {
        "model": model, "group": group, "version": version,
        "rho_pos": rho_pos, "rho_neg": rho_neg,
        "rmse_pos": rmse_pos, "rmse_neg": rmse_neg,
        "asym_sign_agree": sign_agree,
        "per_subj_rho_mean": float(np.nanmean(per_subj_rho)),
        "per_subj_rho_sem": float(np.nanstd(per_subj_rho) / np.sqrt(len(per_subj_rho))),
        "m3_lr_pos": m3_pos.tolist(), "m3_lr_neg": m3_neg.tolist(),
        "dec_alpha_pos": d_pos.tolist(), "dec_alpha_neg": d_neg.tolist(),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--m3", required=True)
    ap.add_argument("--decoded", required=True)
    ap.add_argument("--model", default="one_shot__lossA")
    ap.add_argument("--group", default="mac1A")
    ap.add_argument("--version", default="all")
    args = ap.parse_args()

    m3 = pd.read_csv(args.m3)
    decoded = pd.read_csv(args.decoded)
    r = analyze(m3, decoded, model=args.model, group=args.group, version=args.version)

    print(f"\n=== M3 vs decoded homology: {r['model']} · {r['group']} ({r['version']}) ===")
    print(f"  Spearman rho  (lr_pos vs alpha_pos): {r['rho_pos']:+.3f}")
    print(f"  Spearman rho  (lr_neg vs alpha_neg): {r['rho_neg']:+.3f}")
    print(f"  normalized RMSE (pos / neg):         {r['rmse_pos']:.3f} / {r['rmse_neg']:.3f}")
    print(f"  asymmetry sign agreement:            {r['asym_sign_agree']:.2f}")
    print(f"  per-subject rho (mean ± sem):        {r['per_subj_rho_mean']:+.3f} ± {r['per_subj_rho_sem']:.3f}")
    print(f"  M3 lr_pos per block:  {['%.3f' % v for v in r['m3_lr_pos']]}")
    print(f"  M3 lr_neg per block:  {['%.3f' % v for v in r['m3_lr_neg']]}")
    print(f"  dec alpha_pos/block:  {['%.3f' % v for v in r['dec_alpha_pos']]}")
    print(f"  dec alpha_neg/block:  {['%.3f' % v for v in r['dec_alpha_neg']]}")


if __name__ == "__main__":
    main()
