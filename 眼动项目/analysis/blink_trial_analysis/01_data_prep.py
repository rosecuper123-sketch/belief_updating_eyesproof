"""
01_data_prep.py — Build blink-frequency analysis-ready datasets.

Inputs (per subject, on-disk dir name may contain " (1)"):
  - derivatives/<dir>/<dir>_trial_summary.csv                     # all 4 blocks
  - derivatives/<dir>/window_timecourse_analysis_v2/<dir>_trial_blink_metrics.csv  # feedback rounds only
  - derivatives/<dir>/<dir>_blink_events.csv                      # per-event blink times (Eblink)
  - alignment/aligned/aligned_eye_latents.csv                     # feedback round 2 + M3.1 latents

Outputs:
  - output/analysis_ready_allblocks.csv   # ~1902 rows, all 4 blocks (trial-level blink counts + window rates)
  - output/analysis_ready_fbround2.csv    # 780 rows, feedback round 2 + M3.1 latents (model-combined scaffold)
  - output/tables/data_qc_summary.csv     # per-subject QC summary

Definition decisions (documented in README.md):
  - Count DV is ALWAYS `n_true_blink_events` (== `true_blink_count` from trial_blink_metrics;
    corr=1.0 on shared trials). The looser `n_blinks` is NEVER used.
  - Trial window for the total-trial count = [trial_start_time, trial_end_time]
    (exposure = trial_duration_ms == trial_observed_duration_ms).
  - `aligned.blink_count_trial` uses [fix_onset_time, feedback_onset_time+2000ms] — a DIFFERENT
    window; kept in the fbround2 scaffold only as a diagnostic.
  - Window blink rate rule: a blink is assigned to a window if `blink_start_time` is in
    [window_start, window_end). Rate = count / window_duration_min.
  - No-feedback blocks (1 & 3) have no feedback window -> feedback* rates are NaN there.
"""

from __future__ import annotations

import re
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parent
ANALYSIS_ROOT = ROOT.parent
DERIV_ROOT = ANALYSIS_ROOT / "derivatives"
ALIGNED_CSV = ANALYSIS_ROOT / "alignment" / "aligned" / "aligned_eye_latents.csv"
MANIFEST_CSV = ANALYSIS_ROOT / "data_valid" / "data_valid_manifest.csv"

OUT_ALLBLOCKS = ROOT / "output" / "analysis_ready_allblocks.csv"
OUT_FB2 = ROOT / "output" / "analysis_ready_fbround2.csv"
OUT_QC = ROOT / "output" / "tables" / "data_qc_summary.csv"
OUT_CLEAN_QC = ROOT / "output" / "tables" / "blink_clean_qc.csv"

# On-disk subject dirs (may include " (1)"). Canonical names strip that suffix and are used
# for any join with alignment/aligned outputs.
SUBJECT_DIRS = [
    "S11", "S22", "S23", "S24 (1)", "S25 (1)", "S26 (1)", "S27 (1)",
    "S28", "S29", "S30", "S31", "S32", "S33",
]
BLOCK_IS_FEEDBACK = {2, 4}

# Window definitions (ms), mirroring alignment/config.py
BASELINE_MS = (0, 1000)          # relative to fix_onset_time
FEEDBACK_MS = (0, 2000)          # relative to feedback_onset_time
FB_SUBWINDOWS = {                # relative to feedback_onset_time (pupil script 07 convention)
    "fb_early": (0, 500),
    "fb_mid": (500, 1500),
    "fb_late": (1500, 2000),
}
PRE_FB_MS = 200                  # pre-feedback baseline: [feedback_onset-200, feedback_onset]


def canonical(subject_dir: str) -> str:
    return re.sub(r"\s*\(1\)\s*", "", subject_dir)


def _count_in_window(starts: np.ndarray, w_start: float, w_end: float) -> int:
    """Events whose blink_start_time is in [w_start, w_end)."""
    if len(starts) == 0:
        return 0
    return int(((starts >= w_start) & (starts < w_end)).sum())


def compute_window_counts(events: pd.DataFrame, trial_ids: pd.Series) -> pd.DataFrame:
    """Per-trial window blink counts from blink_events (matched via overlapping_trial_id).

    Returns a DataFrame indexed by trial_id with columns:
      blink_count_baseline, blink_count_decision, blink_count_feedback,
      blink_count_fb_early/mid/late, blink_count_prefb
    """
    ev = events[events["overlapping_trial_id"].notna()].copy()
    ev["overlapping_trial_id"] = ev["overlapping_trial_id"].astype(int)
    # merge with trial timing
    ev = ev.merge(
        trial_ids,
        left_on="overlapping_trial_id",
        right_on="trial_id",
        how="left",
        suffixes=("", "_tr"),
    )
    ev = ev[ev["trial_id"].notna()]

    starts = ev["blink_start_time"].to_numpy()
    fix = ev["fix_onset_time"].to_numpy()
    stim = ev["stimulus_onset_time"].to_numpy()
    resp = ev["response_made_time"].to_numpy()
    fb = ev["feedback_onset_time"].to_numpy()

    ev["in_baseline"] = _mask_in_window(starts, fix, fix + BASELINE_MS[1])
    ev["in_decision"] = _mask_in_window(starts, stim, resp)
    ev["in_feedback"] = _mask_in_window(starts, fb, fb + FEEDBACK_MS[1])
    for name, (a, b) in FB_SUBWINDOWS.items():
        ev[f"in_{name}"] = _mask_in_window(starts, fb, fb + b)
    ev["in_prefb"] = _mask_in_window(starts, fb - PRE_FB_MS, fb)

    cnt_cols = ["in_" + c for c in
                ["baseline", "decision", "feedback", "fb_early", "fb_mid", "fb_late", "prefb"]]
    out = ev.groupby("overlapping_trial_id")[cnt_cols].sum().reset_index()
    out = out.rename(columns={"overlapping_trial_id": "trial_id"})
    out.columns = ["trial_id"] + [c.replace("in_", "blink_count_") for c in cnt_cols]
    return out


def _mask_in_window(starts: np.ndarray, w_start: np.ndarray, w_end: np.ndarray) -> np.ndarray:
    """Vectorized: blink_start_time in [w_start, w_end) elementwise (nan -> False)."""
    ok = ~np.isnan(w_start) & ~np.isnan(w_end)
    m = np.zeros(len(starts), dtype=bool)
    m[ok] = (starts[ok] >= w_start[ok]) & (starts[ok] < w_end[ok])
    return m


def rate_per_min(count: float, duration_ms: float) -> float:
    if pd.isna(duration_ms) or duration_ms <= 0:
        return np.nan
    return count / (duration_ms / 60000.0)


# Blink artifact-cleaning thresholds (ms). Literature-based:
#   < 50         -> drop (artifact / noise)
#   50–80        -> "review" (suspect, kept but flagged)
#   80–800       -> "normal" (kept)
#   > 800        -> "long_blink" (eye closure / drowsiness, kept + flagged)
BLINK_MERGE_GAP_MS = 30   # adjacent events closer than this are merged into one
BLINK_MIN_MS = 50         # below this -> dropped
BLINK_REVIEW_MAX_MS = 80  # [50, 80) -> review
BLINK_LONG_MS = 800       # > this -> long_blink


def clean_blink_events(ev: pd.DataFrame):
    """Clean blink events: merge adjacent (< gap) then classify by duration.

    Order matters: merge first (so two fragments of one blink are joined before
    the short-duration rule can drop them), then classify.

    Returns (ev_clean, stats). ev_clean keeps blink_start_time/blink_end_time/
    blink_duration_ms/overlapping_trial_id + blink_class. stats summarizes raw /
    merged / dropped / flagged counts per subject.
    """
    stats = {"n_raw": int(len(ev))}
    empty = ev.copy()
    empty["blink_class"] = pd.Series(dtype=str)
    if len(ev) == 0:
        stats.update(n_merged_pairs=0, n_clean=0, n_dropped_lt50=0,
                     n_review=0, n_normal=0, n_long_blink=0)
        return empty, stats

    ev = ev.sort_values("blink_start_time").reset_index(drop=True)
    starts = ev["blink_start_time"].to_numpy()
    ends = ev["blink_end_time"].to_numpy()
    tids = ev["overlapping_trial_id"].to_numpy()
    n = len(ev)

    # Merge adjacent events whose gap < BLINK_MERGE_GAP_MS.
    merged_rows = []
    n_merged_pairs = 0
    i = 0
    while i < n:
        s = starts[i]
        e = ends[i]
        j = i
        while j + 1 < n and starts[j + 1] - e < BLINK_MERGE_GAP_MS:
            j += 1
            e = ends[j]
        # first non-NaN overlapping_trial_id in [i, j]
        tid = np.nan
        for k in range(i, j + 1):
            if not pd.isna(tids[k]):
                tid = tids[k]
                break
        merged_rows.append((s, e, e - s, tid))
        n_merged_pairs += (j - i)
        i = j + 1

    out = pd.DataFrame(merged_rows, columns=["blink_start_time", "blink_end_time",
                                             "blink_duration_ms", "overlapping_trial_id"])
    stats["n_merged_pairs"] = n_merged_pairs

    # Drop < BLINK_MIN_MS artifacts.
    n_dropped = int((out["blink_duration_ms"] < BLINK_MIN_MS).sum())
    out = out[out["blink_duration_ms"] >= BLINK_MIN_MS].copy()
    stats["n_dropped_lt50"] = n_dropped

    dur = out["blink_duration_ms"].to_numpy()
    out["blink_class"] = np.where(dur < BLINK_REVIEW_MAX_MS, "review",
                                  np.where(dur <= BLINK_LONG_MS, "normal", "long_blink"))
    stats["n_review"] = int((out["blink_class"] == "review").sum())
    stats["n_normal"] = int((out["blink_class"] == "normal").sum())
    stats["n_long_blink"] = int((out["blink_class"] == "long_blink").sum())
    stats["n_clean"] = int(len(out))
    return out, stats


def build_allblocks():
    frames = []
    clean_stats_list = []
    for dirname in SUBJECT_DIRS:
        subj = canonical(dirname)
        ts = pd.read_csv(DERIV_ROOT / dirname / f"{dirname}_trial_summary.csv")
        ev_raw = pd.read_csv(DERIV_ROOT / dirname / f"{dirname}_blink_events.csv")
        ev, clean_stats = clean_blink_events(ev_raw)
        clean_stats_list.append({"subject": subj, **clean_stats})
        ev_main = ev[ev["blink_class"] != "long_blink"]  # 主分析事件集：review + normal

        # Per-trial window counts from cleaned blink events (matched by trial_id).
        win = compute_window_counts(ev_main, ts[["trial_id", "fix_onset_time", "stimulus_onset_time",
                                                 "response_made_time", "feedback_onset_time"]])
        ts = ts.merge(win, on="trial_id", how="left")
        for c in win.columns.drop("trial_id"):
            ts[c] = ts[c].fillna(0).astype(int)

        # Trial-level blink counts from cleaned events (replaces n_true_blink_events).
        ts["blink_count_clean"] = ts["trial_id"].map(
            ev_main.groupby("overlapping_trial_id").size()).fillna(0).astype(int)
        ts["n_review"] = ts["trial_id"].map(
            ev[ev["blink_class"] == "review"].groupby("overlapping_trial_id").size()).fillna(0).astype(int)
        ts["n_long_blink"] = ts["trial_id"].map(
            ev[ev["blink_class"] == "long_blink"].groupby("overlapping_trial_id").size()).fillna(0).astype(int)
        ts["blink_count_incl_long"] = ts["trial_id"].map(
            ev.groupby("overlapping_trial_id").size()).fillna(0).astype(int)

        df = pd.DataFrame(index=ts.index)
        df["subject"] = subj
        df["subject_dir"] = dirname
        df["block_index"] = ts["block_index"]
        df["block_type"] = np.where(df["block_index"].isin(BLOCK_IS_FEEDBACK), "feedback", "no_feedback")
        df["feedback_round"] = np.where(df["block_index"] == 2, 1,
                                        np.where(df["block_index"] == 4, 2, np.nan))
        df["trial_in_block"] = ts["trial_in_block"]
        df["trial_sequence"] = ts["trial_sequence"]
        df["raw_trial_id"] = ts["trial_id"]
        df["global_trial_id"] = ts["global_trial_id"]

        # Timing
        for c in ["trial_start_time", "trial_end_time", "fix_onset_time", "stimulus_onset_time",
                  "response_made_time", "feedback_onset_time", "iti_onset_time"]:
            df[c] = ts[c]
        # rt_ms not in trial_summary -> compute
        rt = ts["response_made_time"] - ts["stimulus_onset_time"]
        df["rt_ms"] = rt.where((ts["response_made_time"].notna()) & (ts["stimulus_onset_time"].notna()))
        df["trial_duration_ms"] = ts["trial_duration_ms"]

        # Exposure + count DV
        df["duration_sec"] = df["trial_duration_ms"] / 1000.0
        df["log_duration"] = np.log(df["duration_sec"])
        df["blink_count"] = ts["blink_count_clean"]
        df["blink_present"] = (df["blink_count"] > 0).astype(int)
        df["blink_rate_per_min"] = [
            rate_per_min(c, d) for c, d in zip(df["blink_count"], df["trial_duration_ms"])]
        df["n_review"] = ts["n_review"]
        df["n_long_blink"] = ts["n_long_blink"]
        df["blink_count_incl_long"] = ts["blink_count_incl_long"]

        # Window counts & rates
        df["blink_count_baseline"] = ts["blink_count_baseline"]
        df["blink_count_decision"] = ts["blink_count_decision"]
        df["blink_count_feedback"] = ts["blink_count_feedback"]
        df["blink_count_fb_early"] = ts["blink_count_fb_early"]
        df["blink_count_fb_mid"] = ts["blink_count_fb_mid"]
        df["blink_count_fb_late"] = ts["blink_count_fb_late"]
        df["blink_count_prefb"] = ts["blink_count_prefb"]

        df["blink_rate_baseline_per_min"] = df["blink_count_baseline"].map(
            lambda c: rate_per_min(c, BASELINE_MS[1]))
        df["blink_rate_decision_per_min"] = [
            rate_per_min(c, r) for c, r in zip(df["blink_count_decision"], df["rt_ms"])]

        # No-feedback blocks (1 & 3) have no feedback window -> counts & rates are NaN
        no_fb = df["feedback_onset_time"].isna()
        for c in ["blink_count_feedback", "blink_count_fb_early", "blink_count_fb_mid",
                  "blink_count_fb_late", "blink_count_prefb"]:
            df.loc[no_fb, c] = np.nan

        df["blink_rate_feedback_per_min"] = df["blink_count_feedback"].map(
            lambda c: rate_per_min(c, FEEDBACK_MS[1]))
        df["blink_rate_fb_early_per_min"] = df["blink_count_fb_early"].map(
            lambda c: rate_per_min(c, FB_SUBWINDOWS["fb_early"][1]))
        df["blink_rate_fb_mid_per_min"] = df["blink_count_fb_mid"].map(
            lambda c: rate_per_min(c, FB_SUBWINDOWS["fb_mid"][1] - FB_SUBWINDOWS["fb_mid"][0]))
        df["blink_rate_fb_late_per_min"] = df["blink_count_fb_late"].map(
            lambda c: rate_per_min(c, FB_SUBWINDOWS["fb_late"][1] - FB_SUBWINDOWS["fb_late"][0]))
        df["blink_rate_prefb_per_min"] = df["blink_count_prefb"].map(
            lambda c: rate_per_min(c, PRE_FB_MS))

        # QC flags
        for c in ["qc_missing_core_messages", "qc_invalid_time_order", "qc_low_valid_pupil",
                  "qc_duplicate_raw_trial_id", "qc_trial_outside_recording",
                  "qc_trial_crosses_recording_segment", "qc_uses_fallback_end",
                  "qc_missing_feedback_onset", "qc_incomplete_feedback_trial"]:
            if c in ts.columns:
                df[c] = ts[c].fillna(0).astype(int)
        df["valid_pupil_ratio"] = ts["valid_pupil_ratio"]
        df["valid_gaze_ratio"] = ts["valid_gaze_ratio"]

        frames.append(df)

    allb = pd.concat(frames, ignore_index=True)

    # Validity (blink counts depend on timing/duration, not pupil validity)
    allb["analysis_include"] = (
        (allb["qc_invalid_time_order"] == 0)
        & (allb["qc_duplicate_raw_trial_id"] == 0)
        & (allb["qc_trial_outside_recording"] == 0)
        & allb["trial_duration_ms"].notna()
        & allb["fix_onset_time"].notna()
    )

    # Centered predictors
    allb["trial_cwc"] = allb.groupby(["subject", "block_index"])["trial_in_block"].transform(
        lambda x: x - x.mean())
    allb["trial_cwc_sq"] = allb["trial_cwc"] ** 2
    allb["trial_global"] = allb["block_index"] * 100 + allb["trial_in_block"]
    allb["trial_global_cwc"] = allb.groupby("subject")["trial_global"].transform(
        lambda x: x - x.mean())
    allb["rt_cwc"] = allb.groupby("subject")["rt_ms"].transform(lambda x: x - x.mean())
    clean_stats_df = pd.DataFrame(clean_stats_list)
    return allb, clean_stats_df


def build_fbround2(allblocks: pd.DataFrame) -> pd.DataFrame:
    aligned = pd.read_csv(ALIGNED_CSV)
    assert set(aligned["feedback_round"].unique()) == {2}, "aligned should be feedback round 2 only"
    aligned_subjects = set(aligned["subject"].unique())
    canonical_subjects = {canonical(d) for d in SUBJECT_DIRS}
    assert aligned_subjects == canonical_subjects, \
        f"aligned subjects {aligned_subjects} != canonical {canonical_subjects}"

    # trial_blink_metrics feedback round 2 (blocks 2&4 file has feedback_round 1 & 2)
    bm_frames = []
    for dirname in SUBJECT_DIRS:
        subj = canonical(dirname)
        bm = pd.read_csv(DERIV_ROOT / dirname / "window_timecourse_analysis_v2"
                         / f"{dirname}_trial_blink_metrics.csv")
        bm2 = bm[bm["feedback_round"] == 2].copy()
        bm2["subject"] = subj
        bm_frames.append(bm2)
    bm_all = pd.concat(bm_frames, ignore_index=True)
    assert len(bm_all) == 780, f"expected 780 fb-round-2 blink metric rows, got {len(bm_all)}"

    keep_bm = ["subject", "global_trial_id", "true_blink_count", "blink_present",
               "blink_rate_trial_per_min", "trial_observed_duration_ms",
               "feedback_0_500_blink_probability", "feedback_500_1500_blink_probability",
               "feedback_1500_2500_blink_probability"]
    merged = aligned.merge(bm_all[keep_bm], on=["subject", "global_trial_id"], how="left",
                           validate="one_to_one")
    assert merged["true_blink_count"].notna().sum() == 780, "fb-round-2 blink merge incomplete"

    merged = merged.rename(columns={"true_blink_count": "blink_count_raw"})
    merged["duration_sec"] = merged["trial_observed_duration_ms"] / 1000.0
    merged["log_duration"] = np.log(merged["duration_sec"])

    # Cleaned blink counts + window rates computed once in allblocks; carry over by global id.
    ab2 = allblocks[allblocks["feedback_round"] == 2]
    win_cols = ["subject", "global_trial_id",
                "blink_count", "n_review", "n_long_blink", "blink_count_incl_long",
                "blink_rate_baseline_per_min", "blink_rate_decision_per_min",
                "blink_rate_feedback_per_min", "blink_rate_fb_early_per_min",
                "blink_rate_fb_mid_per_min", "blink_rate_fb_late_per_min",
                "blink_rate_prefb_per_min"]
    merged = merged.merge(ab2[win_cols], on=["subject", "global_trial_id"], how="left",
                          validate="one_to_one")

    # Validity
    merged["analysis_include"] = merged["trial_valid"].fillna(False).astype(bool)
    merged["blink_valid"] = (merged["log_duration"].notna()
                             & merged["feedback_onset_time"].notna())

    # Within-subject centering (mirrors pupil 01_data_prep.within_subject_center)
    merged["trial_cwc"] = merged.groupby("subject")["trial_in_block"].transform(
        lambda x: x - x.mean())
    merged["trial_cwc_sq"] = merged["trial_cwc"] ** 2
    merged["rt_cwc"] = merged.groupby("subject")["rt_ms"].transform(lambda x: x - x.mean())

    latent_vars = ["p_time_mean", "L_time_mean", "w_time_mean", "lr_pos_time_mean",
                   "lr_neg_time_mean", "signed_pe_mean", "unsigned_pe_mean",
                   "alpha_used_mean", "belief_update_mean", "transition_proximity_mean",
                   "delta_w_mean", "choice_pred_mean"]
    for var in latent_vars:
        cwc = var.replace("_mean", "_cwc")
        merged[cwc] = merged.groupby("subject")[var].transform(lambda x: x - x.mean())
        merged[var.replace("_mean", "_btw")] = merged.groupby("subject")[var].transform("mean")
        grand = merged[cwc].mean()
        assert abs(grand) < 1e-10, f"{cwc} grand mean = {grand:.2e}, not zero!"
    print("Latent CWC centering verified: all grand means ≈ 0")
    return merged


def build_qc_summary(allblocks: pd.DataFrame, fb2: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for dirname in SUBJECT_DIRS:
        subj = canonical(dirname)
        a = allblocks[allblocks["subject"] == subj]
        f = fb2[fb2["subject"] == subj]
        ev_raw = pd.read_csv(DERIV_ROOT / dirname / f"{dirname}_blink_events.csv")
        _, clean_stats = clean_blink_events(ev_raw)
        n_out = int((ev_raw["overlap_type"] == "outside_trials").sum()) if "overlap_type" in ev_raw.columns else np.nan
        row = {
            "subject": subj,
            "subject_dir": dirname,
            "n_trials_total": int(len(a)),
            "n_trials_b1": int((a["block_index"] == 1).sum()),
            "n_trials_b2": int((a["block_index"] == 2).sum()),
            "n_trials_b3": int((a["block_index"] == 3).sum()),
            "n_trials_b4": int((a["block_index"] == 4).sum()),
            "n_trials_fb_round2": int(len(f)),
            "total_blinks_allblocks": int(a["blink_count"].sum()),
            "mean_rate_b1_per_min": a.loc[a["block_index"] == 1, "blink_rate_per_min"].mean(),
            "mean_rate_b2_per_min": a.loc[a["block_index"] == 2, "blink_rate_per_min"].mean(),
            "mean_rate_b3_per_min": a.loc[a["block_index"] == 3, "blink_rate_per_min"].mean(),
            "mean_rate_b4_per_min": a.loc[a["block_index"] == 4, "blink_rate_per_min"].mean(),
            "mean_rate_fb2_per_min": f["blink_rate_trial_per_min"].mean(),
            "n_blink_present": int(a["blink_present"].sum()),
            "n_analysis_include": int(a["analysis_include"].sum()),
            "n_unmatched_blink_events": n_out,
            "n_blinks_raw": clean_stats["n_raw"],
            "n_blinks_clean": clean_stats["n_clean"],
            "n_merged_pairs": clean_stats["n_merged_pairs"],
            "n_dropped_lt50": clean_stats["n_dropped_lt50"],
            "n_review": clean_stats["n_review"],
            "n_long_blink": clean_stats["n_long_blink"],
        }
        # manifest decision where available (S32/S33 absent from manifest)
        if MANIFEST_CSV.exists():
            man = pd.read_csv(MANIFEST_CSV)
            mrow = man[man["subject"].str.strip() == dirname]
            row["qc_decision"] = mrow["decision"].iloc[0] if len(mrow) else ""
        rows.append(row)
    return pd.DataFrame(rows)


def main() -> None:
    ROOT.joinpath("output/tables").mkdir(parents=True, exist_ok=True)

    print("Building all-blocks dataset ...")
    allb, clean_stats = build_allblocks()
    print(f"  {len(allb)} rows; subjects={sorted(allb['subject'].unique())}")

    print("Building feedback-round-2 scaffold ...")
    fb2 = build_fbround2(allb)
    print(f"  {len(fb2)} rows; per-subject: {fb2.groupby('subject').size().to_dict()}")

    print("Building QC summary ...")
    qc = build_qc_summary(allb, fb2)

    allb.to_csv(OUT_ALLBLOCKS, index=False, encoding="utf-8-sig")
    fb2.to_csv(OUT_FB2, index=False, encoding="utf-8-sig")
    qc.to_csv(OUT_QC, index=False, encoding="utf-8-sig")
    clean_stats.to_csv(OUT_CLEAN_QC, index=False, encoding="utf-8-sig")

    print(f"\nSaved:")
    print(f"  {OUT_ALLBLOCKS}  ({len(allb)} rows × {len(allb.columns)} cols)")
    print(f"  {OUT_FB2}  ({len(fb2)} rows × {len(fb2.columns)} cols)")
    print(f"  {OUT_QC}  ({len(qc)} rows)")
    print(f"  {OUT_CLEAN_QC}  ({len(clean_stats)} rows)")

    # Quick sanity: cross-check one subject's fb2 mean rate
    s11 = fb2[fb2["subject"] == "S11"]["blink_rate_trial_per_min"].mean()
    print(f"\nSanity: S11 fb-round-2 mean blink rate = {s11:.2f} /min")


if __name__ == "__main__":
    main()
