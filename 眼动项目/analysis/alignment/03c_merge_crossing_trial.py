#!/usr/bin/env python
# 03c_merge_crossing_trial.py
# 将 crossing_trial_subject.csv 中的被试级 crossing trial 估计量合并到
# 对齐数据文件和潜变量文件中，支持后续 LMM 等联合分析。
#
# 用法:
#   python 03c_merge_crossing_trial.py --tag full_analysis

import argparse
import pandas as pd
from pathlib import Path


def parse_args():
    p = argparse.ArgumentParser()
    p.add_argument("--project-dir", default=None,
                   help="alignment directory (default: script location)")
    p.add_argument("--tag", default="full_analysis")
    return p.parse_args()


def safe_read_csv(path, **kwargs):
    """Read CSV with encoding fallbacks."""
    for enc in ["utf-8-sig", "utf-8", "latin-1"]:
        try:
            return pd.read_csv(path, encoding=enc, **kwargs)
        except UnicodeDecodeError:
            continue
    raise ValueError(f"Cannot read {path}")


def main():
    args = parse_args()
    if args.project_dir is None:
        project_dir = Path(__file__).resolve().parent
    else:
        project_dir = Path(args.project_dir)

    derived_dir = project_dir / "derived"
    aligned_dir = project_dir / "aligned"
    pupil_dir   = project_dir.parent / "pupil_trial_trajectory" / "output"
    tag = args.tag

    # 1. 读取 crossing trial 数据
    crossing_file = derived_dir / f"{tag}_crossing_trial_subject.csv"
    if not crossing_file.exists():
        raise FileNotFoundError(f"Crossing trial file not found: {crossing_file}\n"
                                f"  Run 03b_crossing_trial_from_theta.R first.")
    crossing = safe_read_csv(crossing_file)
    print(f"[1] Loaded crossing trial data: {len(crossing)} subjects")
    print(f"    Columns: {list(crossing.columns)}")

    # 选择要合并的列
    merge_cols = ["subject", "crossing_prob", "crossing_median",
                  "crossing_q025", "crossing_q100", "crossing_mean", "crossing_sd"]
    crossing_subset = crossing[merge_cols].copy()
    # 重命名为更直观的名称
    crossing_subset = crossing_subset.rename(columns={
        "crossing_prob": "crossing_trial_prob",
        "crossing_median": "crossing_trial_median",
        "crossing_q025": "crossing_trial_q025",
        "crossing_q100": "crossing_trial_q975",
        "crossing_mean": "crossing_trial_mean",
        "crossing_sd": "crossing_trial_sd",
    })
    print(f"    Merge columns: {list(crossing_subset.columns)}")

    # 2. 更新 trial_latents.csv (14 subjects × 60 trials = 840 rows)
    latents_file = derived_dir / f"{tag}_trial_latents.csv"
    if latents_file.exists():
        latents = safe_read_csv(latents_file)
        print(f"\n[2] Loaded trial latents: {len(latents)} rows, {latents['subject'].nunique()} subjects")
        latents = latents.merge(crossing_subset, on="subject", how="left")
        latents.to_csv(latents_file, index=False, encoding="utf-8-sig")
        print(f"    Updated: {latents_file}")
        # 打印每被试 crossing trial
        subj_summary = latents.groupby("subject")[
            ["crossing_trial_median", "crossing_trial_prob"]
        ].first().reset_index()
        print("    Per-subject crossing trial:")
        for _, row in subj_summary.iterrows():
            med = row["crossing_trial_median"]
            prob = row["crossing_trial_prob"]
            med_str = f"{med:.0f}" if pd.notna(med) else "NA (never)"
            print(f"      {row['subject']:>5s}: median={med_str:>12s}, prob={prob:.4f}")
    else:
        print(f"\n[2] SKIP: trial latents not found at {latents_file}")

    # 3. 更新 aligned_eye_latents.csv (13 subjects × 60 trials, with eye data)
    aligned_file = aligned_dir / "aligned_eye_latents.csv"
    if aligned_file.exists():
        aligned = safe_read_csv(aligned_file)
        print(f"\n[3] Loaded aligned eye latents: {len(aligned)} rows, {aligned['subject'].nunique()} subjects")
        # 检查是否已有 crossing 列，有则先删除
        existing_crossing_cols = [c for c in aligned.columns if c.startswith("crossing_trial_")]
        if existing_crossing_cols:
            aligned = aligned.drop(columns=existing_crossing_cols)
            print(f"    Dropped existing crossing columns: {existing_crossing_cols}")
        aligned = aligned.merge(crossing_subset, on="subject", how="left")
        aligned.to_csv(aligned_file, index=False, encoding="utf-8-sig")
        print(f"    Updated: {aligned_file}")
    else:
        print(f"\n[3] SKIP: aligned eye latents not found at {aligned_file}")

    # 4. 更新 pupil trajectory analysis_ready.csv (如果存在)
    analysis_file = pupil_dir / "analysis_ready.csv"
    if analysis_file.exists():
        analysis = safe_read_csv(analysis_file)
        print(f"\n[4] Loaded analysis_ready.csv: {len(analysis)} rows, {analysis['subject'].nunique()} subjects")
        existing_crossing_cols = [c for c in analysis.columns if c.startswith("crossing_trial_")]
        if existing_crossing_cols:
            analysis = analysis.drop(columns=existing_crossing_cols)
            print(f"    Dropped existing crossing columns: {existing_crossing_cols}")
        analysis = analysis.merge(crossing_subset, on="subject", how="left")
        analysis.to_csv(analysis_file, index=False, encoding="utf-8-sig")
        print(f"    Updated: {analysis_file}")
    else:
        print(f"\n[4] SKIP: analysis_ready.csv not found at {analysis_file}")

    # 5. 打印汇总
    print("\n" + "=" * 60)
    print("Crossing Trial Merge Summary")
    print("=" * 60)
    print(f"Source: {crossing_file}")
    print(f"Columns added: crossing_trial_prob, crossing_trial_median, "
          f"crossing_trial_q025, crossing_trial_q975, crossing_trial_mean, crossing_trial_sd")
    print(f"\nInterpretation:")
    print(f"  crossing_trial_median = median trial (1-60) when strategy switches")
    print(f"    (L evidence accumulator first exceeds theta threshold)")
    print(f"  crossing_trial_prob   = probability that switching occurs within 60 trials")
    print(f"  NA = subject never crosses (e.g., S26 with p0=0.5 → L always 0)")
    print(f"\nNote: crossing trial is a SUBJECT-LEVEL constant (not trial-varying).")
    print(f"It is computed from theta posterior draws × deterministic L trajectory.")
    print(f"L trajectory depends only on p0 and the observed reward sequence.")


if __name__ == "__main__":
    main()
