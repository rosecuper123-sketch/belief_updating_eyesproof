"""
01_data_prep.py — Load aligned eye+latent data, clean, within-subject center, output analysis-ready CSV.

Input:  ../../alignment/aligned/aligned_eye_latents.csv
Output: output/analysis_ready.csv
"""

from __future__ import annotations

import pandas as pd
import numpy as np
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ALIGNED_CSV = ROOT.parent / "alignment" / "aligned" / "aligned_eye_latents.csv"
SUBWINDOW_CSV = ROOT / "output" / "feedback_subwindows.csv"
OUTPUT_CSV = ROOT / "output" / "analysis_ready.csv"

# Feedback sub-window pupil variables (primary DVs)
SUBWINDOW_DV_VARS = [
    "fb_early_fix_corrected",
    "fb_mid_fix_corrected",
    "fb_late_fix_corrected",
]

# Alternative correction method (pre-fb baseline)
SUBWINDOW_PREFB_VARS = [
    "fb_early_prefb_corrected",
    "fb_mid_prefb_corrected",
    "fb_late_prefb_corrected",
]

# Columns to keep from aligned data
KEEP_COLS = [
    "subject",
    "feedback_round",
    "trial_in_block",
    "global_trial_id",
    "rt_ms",
    "blink_count_trial",
    # Pupil windows
    "baseline_pupil_mean",
    "baseline_valid",
    "decision_pupil_corrected",
    "decision_valid",
    "feedback_pupil_corrected",
    "feedback_valid",
    "trial_valid",
    "trial_valid_ratio",
    # Behavior
    "choice_x",
    "reward_x",
    "score",
    "p0",
    # M3.1 latents (use posterior means)
    "w_time_mean",
    "lr_pos_time_mean",
    "lr_neg_time_mean",
    "signed_pe_mean",
    "unsigned_pe_mean",
    "alpha_used_mean",
    "belief_update_mean",
    "transition_proximity_mean",
    "delta_w_mean",
]


def load_and_clean(path: Path) -> pd.DataFrame:
    df = pd.read_csv(path)
    print(f"Loaded {len(df)} rows, {len(df.columns)} columns")

    # Verify only feedback_round=2
    assert set(df["feedback_round"].unique()) == {2}, \
        f"Expected only feedback_round=2, got {df['feedback_round'].unique()}"

    # Keep subset
    available = [c for c in KEEP_COLS if c in df.columns]
    missing = [c for c in KEEP_COLS if c not in df.columns]
    if missing:
        print(f"Warning: {len(missing)} columns not found: {missing}")

    df_out = df[available].copy()
    print(f"Kept {len(df_out)} rows, {len(df_out.columns)} columns")

    # Mark analysis filter
    df_out["analysis_include"] = df_out["trial_valid"].fillna(False).astype(bool)
    df_out["all_windows_valid"] = (
        df_out.get("baseline_valid", True).fillna(False)
        & df_out.get("decision_valid", True).fillna(False)
        & df_out.get("feedback_valid", True).fillna(False)
    )

    print(f"trial_valid=True: {df_out['analysis_include'].sum()} rows")
    print(f"all_windows_valid=True: {df_out['all_windows_valid'].sum()} rows")

    print("\nSubjects:", sorted(df_out["subject"].unique()))
    print(f"Subjects with <60 trial_valid:")
    for subj in sorted(df_out["subject"].unique()):
        sub_df = df_out[df_out["subject"] == subj]
        n_valid = sub_df["analysis_include"].sum()
        if n_valid < 60:
            print(f"  {subj}: {n_valid}/60")

    return df_out


def within_subject_center(df: pd.DataFrame) -> pd.DataFrame:
    """Group-mean center continuous predictors within each subject."""
    # Trial index
    df["trial_cwc"] = df.groupby("subject")["trial_in_block"].transform(
        lambda x: x - x.mean()
    )
    df["trial_cwc_sq"] = df["trial_cwc"] ** 2

    # RT
    df["rt_cwc"] = df.groupby("subject")["rt_ms"].transform(
        lambda x: x - x.mean()
    )

    # M3.1 latent variables
    latent_vars = [
        "w_time_mean",
        "lr_pos_time_mean",
        "lr_neg_time_mean",
        "signed_pe_mean",
        "unsigned_pe_mean",
        "alpha_used_mean",
        "belief_update_mean",
        "transition_proximity_mean",
        "delta_w_mean",
    ]

    for var in latent_vars:
        if var in df.columns:
            cwc_name = var.replace("_mean", "_cwc")
            df[cwc_name] = df.groupby("subject")[var].transform(
                lambda x: x - x.mean()
            )

    # Between-subject means (for within/between separation if needed)
    # --- existing latents ---
    for var in latent_vars:
        if var in df.columns:
            btw_name = var.replace("_mean", "_btw")
            df[btw_name] = df.groupby("subject")[var].transform("mean")

    # --- feedback sub-window pupil variables ---
    subwindow_vars = SUBWINDOW_DV_VARS + SUBWINDOW_PREFB_VARS
    for var in subwindow_vars:
        if var in df.columns:
            cwc_name = f"{var}_cwc"
            df[cwc_name] = df.groupby("subject")[var].transform(
                lambda x: x - x.mean()
            )
            btw_name = f"{var}_btw"
            df[btw_name] = df.groupby("subject")[var].transform("mean")

    # Pre-fb baseline — also center (useful as covariate)
    if "pre_fb_baseline_mean" in df.columns:
        df["pre_fb_baseline_cwc"] = df.groupby("subject")["pre_fb_baseline_mean"].transform(
            lambda x: x - x.mean()
        )

    # Verify centering — existing latents
    for var in latent_vars:
        cwc_name = var.replace("_mean", "_cwc")
        if cwc_name in df.columns:
            grand_mean = df[cwc_name].mean()
            assert abs(grand_mean) < 1e-10, \
                f"{cwc_name} grand mean = {grand_mean:.2e}, not zero!"

    # Verify centering — sub-window vars
    subwindow_vars_verify = SUBWINDOW_DV_VARS + SUBWINDOW_PREFB_VARS
    for var in subwindow_vars_verify:
        cwc_name = f"{var}_cwc"
        if cwc_name in df.columns:
            grand_mean = df[cwc_name].mean()
            assert abs(grand_mean) < 1e-10, \
                f"{cwc_name} grand mean = {grand_mean:.2e}, not zero!"

    print("\nWithin-subject centering verified: all CWC variables have grand mean ≈ 0")

    return df


def main():
    ROOT.joinpath("output").mkdir(parents=True, exist_ok=True)

    df = load_and_clean(ALIGNED_CSV)

    # Merge feedback sub-window data
    if SUBWINDOW_CSV.exists():
        print(f"\nMerging feedback sub-windows from {SUBWINDOW_CSV.name} ...")
        subwin = pd.read_csv(SUBWINDOW_CSV)
        # Keep merge keys + pupil columns only (exclude trial_in_block which is redundant)
        merge_cols = ["subject", "global_trial_id"]
        pupil_cols = [c for c in subwin.columns if c not in merge_cols
                      and c != "trial_in_block"]
        subwin = subwin[merge_cols + pupil_cols]
        df = df.merge(subwin, on=merge_cols, how="left")
        n_merged = df["fb_early_mean"].notna().sum()
        print(f"  Merged: {n_merged}/{len(df)} rows have sub-window data")
        print(f"  Added {len(pupil_cols)} sub-window columns")
    else:
        print(f"\n[WARN] Sub-window file not found: {SUBWINDOW_CSV}")
        print("  Run 07_feedback_subwindows.py first to generate it.")

    df = within_subject_center(df)

    # Save
    df.to_csv(OUTPUT_CSV, index=False, encoding="utf-8-sig")
    print(f"\nSaved {len(df)} rows × {len(df.columns)} columns to {OUTPUT_CSV}")

    # Quick summary
    print("\n=== Variable Summary (analysis_include=True) ===")
    sub = df[df["analysis_include"]]
    pupil_vars = ["baseline_pupil_mean", "decision_pupil_corrected", "feedback_pupil_corrected"]
    pupil_vars.extend(SUBWINDOW_DV_VARS)
    for v in pupil_vars:
        if v in sub.columns:
            print(f"  {v}: M={sub[v].mean():.1f}, SD={sub[v].std():.1f}, "
                  f"range=[{sub[v].min():.1f}, {sub[v].max():.1f}]")


if __name__ == "__main__":
    main()
