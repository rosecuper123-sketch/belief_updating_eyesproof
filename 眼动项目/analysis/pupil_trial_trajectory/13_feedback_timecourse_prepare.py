"""
13_feedback_timecourse_prepare.py — Build feedback-locked pupil timecourse dataset.

Phase 1 of the advanced pupil–model joint analysis.
Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md

Reads sample-level preprocessed pupil (1000 Hz) + trial-level M3.1 latents,
aligns samples to feedback onset, applies an anti-aliasing low-pass BEFORE
decimation (pupil_size_filtered is a rolling-median smooth, NOT a true low-pass),
decimates to 100 Hz (primary) and 50 Hz (sensitivity), computes per-trial
pre-feedback baselines (-200..0 primary, -500..0 sensitivity), within-subject
centered + z-scored predictors, the continuous PE×state interaction, and
trial-level gaze nuisance (mean gaze_x / gaze_y over the epoch).

Epoch: [-1000, +2000] ms relative to feedback onset (ITI onset ~ +2000 ms,
a hard epoch boundary — no cross-trial sampling).

Trial-level variables come exclusively from alignment/aligned/aligned_eye_latents.csv
using the verified columns reward_y / choice_y (reward_x / choice_x are empty and
must NOT be used).

Outputs:
  output/advanced/data/feedback_timecourse_100hz.csv   (300 time points, 10 ms)
  output/advanced/data/feedback_timecourse_50hz.csv    (150 time points, 20 ms)
  output/advanced/qc/prep_coverage_summary.csv         (per-subject coverage QC)

Usage:
  python 13_feedback_timecourse_prepare.py [--subjects S22,S23] [--max-subjects N]
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from scipy.signal import butter, sosfiltfilt

ROOT = Path(__file__).resolve().parent
ALIGNED_CSV = ROOT.parent / "alignment" / "aligned" / "aligned_eye_latents.csv"
DERIVATIVES_DIR = ROOT.parent / "derivatives"
OUT_DIR = ROOT / "output" / "advanced" / "data"
QC_DIR = ROOT / "output" / "advanced" / "qc"
OUT_DIR.mkdir(parents=True, exist_ok=True)
QC_DIR.mkdir(parents=True, exist_ok=True)

# ── Analysis parameters (single source of truth for this prep) ────────────
EPOCH_MS = (-1000, 2000)          # feedback-locked epoch (ITI starts ~ +2000 ms)
BASELINE_200 = (-200, 0)          # primary pre-feedback baseline
BASELINE_500 = (-500, 0)          # sensitivity pre-feedback baseline
LOWPASS_CUTOFF_HZ = 40.0          # anti-alias Butterworth, applied before decimation
BUTTER_ORDER = 4
EDGE_PAD_MS = 50                  # extra samples each side for filtfilt edge effects
TARGET_HZ = 100                   # primary decimation
SENS_HZ = 50                      # sensitivity decimation
MIN_VALID_RATIO = 0.50            # bin validity threshold (flag only; filtering in R)
SAMPLE_RATE = 1000

# Trial-level columns kept from aligned_eye_latents.csv
TRIAL_COLS = [
    "trial_in_block", "global_trial_id", "rt_ms", "blink_count_trial",
    "trial_valid", "choice_y", "reward_y", "p0", "score",
    "p_time_mean", "L_time_mean", "w_time_mean", "signed_pe_mean",
    "unsigned_pe_mean", "crossing_trial_prob", "baseline_pupil_mean",
    "feedback_onset_time",
    "unsigned_pe_z", "w_z", "rt_z", "trial_z", "pe_x_w",
]
# Predictors to within-subject center + z-scale (in SD units); column names = {key}_z
ZSCORE_VARS = {"unsigned_pe": "unsigned_pe_mean", "w": "w_time_mean",
               "rt": "rt_ms", "trial": "trial_in_block"}


# ── Subject normalization / file discovery (mirrors 07_feedback_subwindows.py) ──
def canonical_subject(value: object) -> str:
    """Normalize subject ID: S24(1), S 24, SUB024 -> S24."""
    match = re.search(r"S(?:UB)?\s*0*(\d+)", str(value), flags=re.IGNORECASE)
    if not match:
        raise ValueError(f"Cannot parse subject ID from {value!r}")
    return f"S{int(match.group(1))}"


def find_pupil_samples_file(subject_canon: str) -> Path:
    """Locate *_pupil_samples_preprocessed.csv for a canonical subject."""
    for d in DERIVATIVES_DIR.iterdir():
        if not d.is_dir():
            continue
        try:
            if canonical_subject(d.name) != subject_canon:
                continue
        except ValueError:
            continue
        wta = d / "window_timecourse_analysis_v2"
        if not wta.exists():
            continue
        for f in wta.glob("*_pupil_samples_preprocessed.csv"):
            try:
                if canonical_subject(f.stem.replace("_pupil_samples_preprocessed", "")) == subject_canon:
                    return f
            except ValueError:
                continue
    raise FileNotFoundError(f"No pupil samples file for {subject_canon}")


# ── Helpers ────────────────────────────────────────────────────────────────
def _window_mean(seg_t: np.ndarray, x: np.ndarray, t0: float, t1: float) -> float:
    m = (seg_t >= t0) & (seg_t < t1)
    v = x[m]
    v = v[np.isfinite(v)]
    return float(v.mean()) if v.size else np.nan


def _decimate_bins(seg_t: np.ndarray, filt: np.ndarray, hz: int
                   ) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Mean pupil + valid_ratio per bin at target hz over the epoch.
    Returns (centers_ms, bin_means, bin_ratios). Bins without samples -> ratio 0."""
    width = SAMPLE_RATE // hz
    centers = np.arange(EPOCH_MS[0] + width / 2.0, EPOCH_MS[1], width)
    n_bins = len(centers)
    means = np.full(n_bins, np.nan)
    ratios = np.zeros(n_bins)
    for k, c in enumerate(centers):
        m = (seg_t >= c - width / 2.0) & (seg_t < c + width / 2.0)
        n_total = int(m.sum())
        if n_total == 0:
            continue
        v = filt[m]
        nv = int(np.isfinite(v).sum())
        ratios[k] = nv / n_total
        if nv > 0:
            means[k] = float(v[np.isfinite(v)].mean())
    return centers, means, ratios


def build_subject(subject_canon: str, trials: pd.DataFrame) -> tuple[list[dict], list[dict]]:
    """Return (rows100, rows50) for one subject. One dict per bin-row."""
    samples_file = find_pupil_samples_file(subject_canon)
    samples = pd.read_csv(
        samples_file, encoding="utf-8-sig",
        usecols=lambda c: c in {"time", "pupil_size_filtered", "is_blink_padded",
                                "gaze_x", "gaze_y"},
    )
    samples["time"] = pd.to_numeric(samples["time"], errors="coerce")
    samples = samples.dropna(subset=["time"]).sort_values("time").reset_index(drop=True)
    times = samples["time"].to_numpy(dtype=float)
    pupil = pd.to_numeric(samples["pupil_size_filtered"], errors="coerce").to_numpy(dtype=float)
    blink = samples["is_blink_padded"].fillna(False).astype(bool).to_numpy()
    gx = pd.to_numeric(samples["gaze_x"], errors="coerce").to_numpy(dtype=float)
    gy = pd.to_numeric(samples["gaze_y"], errors="coerce").to_numpy(dtype=float)

    sos = butter(BUTTER_ORDER, LOWPASS_CUTOFF_HZ, "low", fs=SAMPLE_RATE, output="sos")

    rows100: list[dict] = []
    rows50: list[dict] = []
    n_skip = 0

    for _, tr in trials.iterrows():
        fb = float(tr["feedback_onset_time"])
        if not np.isfinite(fb):
            n_skip += 1
            continue

        # Trial segment (with edge padding for filtfilt)
        i0 = int(np.searchsorted(times, fb + EPOCH_MS[0] - EDGE_PAD_MS, side="left"))
        i1 = int(np.searchsorted(times, fb + EPOCH_MS[1] + EDGE_PAD_MS, side="left"))
        if i1 <= i0 + 10:
            n_skip += 1
            continue

        seg_t = times[i0:i1] - fb
        seg_p = pupil[i0:i1].copy()
        seg_valid = np.isfinite(seg_p) & ~blink[i0:i1]

        # Anti-alias low-pass: interpolate remaining NaN gaps, zero-phase filter,
        # then re-mask invalid samples. (Rolling-median smoothing is not a true
        # low-pass; this Butterworth prevents aliasing into the decimated band.)
        filled = (pd.Series(seg_p)
                  .interpolate(method="linear", limit_area="inside")
                  .ffill().bfill().to_numpy(dtype=float))
        filt = sosfiltfilt(sos, filled)
        filt = np.where(seg_valid, filt, np.nan)

        # Baselines from the low-passed signal within each window
        b200 = _window_mean(seg_t, filt, BASELINE_200[0], BASELINE_200[1])
        b500 = _window_mean(seg_t, filt, BASELINE_500[0], BASELINE_500[1])

        # Gaze trial means over the analysis epoch
        gmask = ((seg_t >= EPOCH_MS[0]) & (seg_t < EPOCH_MS[1])
                 & np.isfinite(gx[i0:i1]) & np.isfinite(gy[i0:i1]))
        gx_mean = float(gx[i0:i1][gmask].mean()) if gmask.any() else np.nan
        gy_mean = float(gy[i0:i1][gmask].mean()) if gmask.any() else np.nan

        common = {
            "subject": subject_canon,
            "global_trial_id": tr["global_trial_id"],
            "trial_in_block": tr["trial_in_block"],
            "trial_valid": tr["trial_valid"],
            "reward": tr["reward_y"],
            "choice": tr["choice_y"],
            "rt_ms": tr["rt_ms"],
            "blink_count_trial": tr["blink_count_trial"],
            "p_time": tr["p_time_mean"],
            "signed_pe": tr["signed_pe_mean"],
            "unsigned_pe": tr["unsigned_pe_mean"],
            "w_pre": tr["w_time_mean"],
            "L_pre": tr["L_time_mean"],
            "crossing_trial_prob": tr["crossing_trial_prob"],
            "p0": tr["p0"],
            "score": tr["score"],
            "baseline_pupil_mean": tr["baseline_pupil_mean"],
            "prefb_baseline_200": b200,
            "prefb_baseline_500": b500,
            "gaze_x_mean": gx_mean,
            "gaze_y_mean": gy_mean,
            "unsigned_pe_z": tr["unsigned_pe_z"],
            "w_z": tr["w_z"],
            "rt_z": tr["rt_z"],
            "trial_z": tr["trial_z"],
            "pe_x_w": tr["pe_x_w"],
        }

        for hz, out_rows, prefix in ((TARGET_HZ, rows100, "100"), (SENS_HZ, rows50, "50")):
            centers, means, ratios = _decimate_bins(seg_t, filt, hz)
            for c, mu, ratio in zip(centers, means, ratios):
                row = dict(common)
                row["time_from_feedback_ms"] = int(round(c))
                row["pupil"] = mu
                row["valid_ratio"] = ratio
                row["bin_valid"] = ratio >= MIN_VALID_RATIO
                row["pupil_prefb_corrected"] = mu - b200 if (np.isfinite(mu) and np.isfinite(b200)) else np.nan
                row["pupil_prefb_corrected_500"] = mu - b500 if (np.isfinite(mu) and np.isfinite(b500)) else np.nan
                out_rows.append(row)

    if n_skip:
        print(f"    skipped {n_skip} trials (no feedback onset / no samples)")
    return rows100, rows50


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--subjects", default=None, help="comma-separated subset, e.g. S22,S23")
    ap.add_argument("--max-subjects", type=int, default=None)
    args = ap.parse_args()

    aligned = pd.read_csv(ALIGNED_CSV, encoding="utf-8-sig")
    fb = aligned[aligned["feedback_round"] == 2].copy()
    print(f"aligned feedback_round=2: {len(fb)} rows, {fb['subject'].nunique()} subjects")

    # Within-subject centering + z-scaling (trial level, before expansion to bins)
    for zname, raw_col in ZSCORE_VARS.items():
        m = fb.groupby("subject")[raw_col].transform("mean")
        s = fb.groupby("subject")[raw_col].transform("std")
        fb[f"{zname}_z"] = (fb[raw_col] - m) / s
    fb["pe_x_w"] = fb["unsigned_pe_z"] * fb["w_z"]

    subjects = sorted(fb["subject"].unique())
    if args.subjects:
        subjects = [s for s in args.subjects.split(",") if s]
    if args.max_subjects:
        subjects = subjects[: args.max_subjects]
    print(f"Processing {len(subjects)} subjects: {', '.join(subjects)}")

    all100: list[dict] = []
    all50: list[dict] = []
    coverage_rows = []
    for subj in subjects:
        trials = fb[fb["subject"] == subj][TRIAL_COLS].reset_index(drop=True)
        print(f"  {subj}: {len(trials)} trials ...", flush=True)
        try:
            r100, r50 = build_subject(subj, trials)
        except FileNotFoundError as e:
            print(f"    ERROR: {e}")
            continue
        all100.extend(r100)
        all50.extend(r50)
        # Coverage QC: trials with >=50% valid bins across [0, 2000]
        if r100:
            df = pd.DataFrame(r100)
            t2000 = df[(df["time_from_feedback_ms"] >= 0) & (df["time_from_feedback_ms"] < 2000)]
            per_trial = t2000.groupby("global_trial_id")["bin_valid"].mean()
            coverage_rows.append({
                "subject": subj, "n_trials": len(trials),
                "n_valid_bins_ge50pct": int((per_trial >= 0.5).sum()),
                "n_trial_valid_aligned": int(trials["trial_valid"].astype(bool).sum()),
            })

    if not all100:
        print("ERROR: no data produced.")
        sys.exit(1)

    cols = ["subject", "global_trial_id", "trial_in_block", "trial_valid",
            "time_from_feedback_ms", "pupil", "pupil_prefb_corrected",
            "pupil_prefb_corrected_500", "valid_ratio", "bin_valid",
            "prefb_baseline_200", "prefb_baseline_500", "baseline_pupil_mean",
            "reward", "choice", "p_time", "signed_pe", "unsigned_pe", "w_pre",
            "L_pre", "crossing_trial_prob", "p0", "score", "rt_ms",
            "blink_count_trial", "trial_z", "rt_z", "unsigned_pe_z", "w_z",
            "pe_x_w", "gaze_x_mean", "gaze_y_mean"]

    for path, rows, hz in ((OUT_DIR / "feedback_timecourse_100hz.csv", all100, TARGET_HZ),
                           (OUT_DIR / "feedback_timecourse_50hz.csv", all50, SENS_HZ)):
        df = pd.DataFrame(rows)[cols]
        df.to_csv(path, index=False, encoding="utf-8-sig")
        n = df["bin_valid"].sum()
        print(f"\nSaved {len(df)} bin-rows × {len(df.columns)} cols ({hz} Hz) → {path}")
        print(f"  bin_valid(≥{MIN_VALID_RATIO}): {n} ({100*n/len(df):.1f}%)")

    cov = pd.DataFrame(coverage_rows)
    cov_path = QC_DIR / "prep_coverage_summary.csv"
    cov.to_csv(cov_path, index=False, encoding="utf-8-sig")
    print(f"\nCoverage summary → {cov_path}")
    print(cov.to_string(index=False))


if __name__ == "__main__":
    main()
