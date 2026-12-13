"""
07_feedback_subwindows.py — Extract feedback sub-window pupil metrics from preprocessed samples.

Reads per-subject pupil_samples_preprocessed.csv (sample-level, 1000Hz) and extracts
three temporally-separated sub-windows within the feedback epoch:

    fb_early : [0, 500] ms   — PE/surprise-driven initial dilation
    fb_mid   : [500, 1500] ms — belief updating, peak phasic dilation
    fb_late  : [1500, 2000] ms — recovery/resolution

Two baseline correction methods are computed:
    fixation-corrected : subwindow_mean - baseline_pupil_mean (consistent with original analysis)
    pre-fb corrected    : subwindow_mean - pre_fb_pupil_mean (last 200ms before feedback)

Output: output/feedback_subwindows.csv (780 rows × 13 subjects × 60 trials)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd


# ── Paths ────────────────────────────────────────────────────────────────
ROOT = Path(__file__).resolve().parent
ALIGNED_DIR = ROOT.parent / "alignment" / "aligned"
DERIVATIVES_DIR = ROOT.parent / "derivatives"
OUTPUT_DIR = ROOT / "output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# ── Sub-window definitions ───────────────────────────────────────────────
SUBWINDOWS = [
    ("fb_early", 0, 500),
    ("fb_mid", 500, 1500),
    ("fb_late", 1500, 2000),
]
PRE_FB_WINDOW_MS = 200  # pre-feedback baseline width
MIN_VALID_RATIO = 0.50


def canonical_subject(value: object) -> str:
    """Normalize subject ID: S24(1), S 24, SUB024 → S24."""
    match = re.search(r"S(?:UB)?\s*0*(\d+)", str(value), flags=re.IGNORECASE)
    if not match:
        raise ValueError(f"Cannot parse subject ID from {value!r}")
    return f"S{int(match.group(1))}"


def find_derivatives_dir(subject_canon: str) -> tuple[Path, Path]:
    """
    Find the subject directory and window_timecourse_analysis_v2 subdirectory
    within derivatives/, handling naming variations like 'S24 (1)'.
    Returns (subject_dir, wta_dir).
    """
    candidates = []
    for d in DERIVATIVES_DIR.iterdir():
        if d.is_dir():
            try:
                if canonical_subject(d.name) == subject_canon:
                    candidates.append(d)
            except ValueError:
                continue

    if not candidates:
        raise FileNotFoundError(f"No derivatives directory for {subject_canon}")
    # Prefer the one without "(1)" if multiple
    candidates.sort(key=lambda p: "(" in p.name)
    subj_dir = candidates[0]
    wta_dir = subj_dir / "window_timecourse_analysis_v2"
    if not wta_dir.exists():
        raise FileNotFoundError(f"No window_timecourse_analysis_v2/ in {subj_dir}")
    return subj_dir, wta_dir


def find_pupil_samples_file(wta_dir: Path, subject_canon: str) -> Path:
    """Find *_pupil_samples_preprocessed.csv in wta_dir."""
    for f in wta_dir.glob("*_pupil_samples_preprocessed.csv"):
        inferred = f.stem.replace("_pupil_samples_preprocessed", "")
        try:
            if canonical_subject(inferred) == subject_canon:
                return f
        except ValueError:
            continue
    raise FileNotFoundError(f"No pupil samples file for {subject_canon} in {wta_dir}")


def extract_subject(subject_label: str, subj_canon: str) -> list[dict]:
    """
    Extract sub-window pupil metrics for one subject (feedback_round=2 only).
    Returns list of dicts, one per trial.
    """
    eye_csv = ALIGNED_DIR / f"{subj_canon}_eye_windows.csv"
    if not eye_csv.exists():
        print(f"  WARNING: No eye_windows file at {eye_csv}, skipping.")
        return []

    trials = pd.read_csv(eye_csv, encoding="utf-8-sig")
    trials = trials[trials["feedback_round"] == 2].copy()
    if trials.empty:
        print(f"  WARNING: No feedback_round=2 trials for {subj_canon}, skipping.")
        return []

    _, wta_dir = find_derivatives_dir(subj_canon)
    samples_file = find_pupil_samples_file(wta_dir, subj_canon)

    samples = pd.read_csv(samples_file, encoding="utf-8-sig",
                          usecols=lambda c: c in {"time", "pupil_size_filtered",
                                                   "is_blink_padded", "pupil_size_clean",
                                                   "pupil_size_raw"})
    samples["time"] = pd.to_numeric(samples["time"], errors="coerce")
    samples = samples.sort_values("time").reset_index(drop=True)
    times = samples["time"].values

    # Determine pupil column
    if "pupil_size_filtered" in samples.columns:
        pupil_col = "pupil_size_filtered"
    elif "pupil_size_clean" in samples.columns:
        pupil_col = "pupil_size_clean"
    else:
        pupil_col = "pupil_size_raw"
    pupil_vals = samples[pupil_col].values.astype(float)

    has_blink = "is_blink_padded" in samples.columns
    blink_vals = samples["is_blink_padded"].values.astype(bool) if has_blink else None

    rows = []
    for _, trial in trials.iterrows():
        fb_time = float(trial["feedback_onset_time"])
        baseline_pupil = float(trial["baseline_pupil_mean"])
        global_tid = int(trial["global_trial_id"])
        tib = int(trial["trial_in_block"])

        # Ensure valid fb_time
        if not np.isfinite(fb_time):
            rows.append(_empty_row(subj_canon, global_tid, tib))
            continue

        # ── Pre-feedback baseline ──
        pre_fb_mean = _window_mean(times, pupil_vals, blink_vals,
                                    fb_time - PRE_FB_WINDOW_MS, fb_time)

        row = {
            "subject": subj_canon,
            "global_trial_id": global_tid,
            "trial_in_block": tib,
            "pre_fb_baseline_mean": pre_fb_mean,
        }

        # ── Sub-windows ──
        for name, start_ms, end_ms in SUBWINDOWS:
            mean_val, valid_ratio = _window_mean_and_ratio(
                times, pupil_vals, blink_vals,
                fb_time + start_ms, fb_time + end_ms
            )
            row[f"{name}_mean"] = mean_val
            row[f"{name}_valid_ratio"] = valid_ratio
            row[f"{name}_valid"] = valid_ratio >= MIN_VALID_RATIO

            # Fixation-baseline correction
            if mean_val is not None and np.isfinite(baseline_pupil):
                row[f"{name}_fix_corrected"] = mean_val - baseline_pupil
            else:
                row[f"{name}_fix_corrected"] = None

            # Pre-fb baseline correction
            if (mean_val is not None and pre_fb_mean is not None
                    and np.isfinite(pre_fb_mean)):
                row[f"{name}_prefb_corrected"] = mean_val - pre_fb_mean
            else:
                row[f"{name}_prefb_corrected"] = None

        rows.append(row)

    return rows


def _window_mean(times: np.ndarray, pupil: np.ndarray, blink: np.ndarray | None,
                 t_start: float, t_end: float) -> float | None:
    """Compute mean pupil in [t_start, t_end), excluding NaN and blink."""
    i0 = int(np.searchsorted(times, t_start, side="left"))
    i1 = int(np.searchsorted(times, t_end, side="left"))
    if i1 <= i0:
        return None
    vals = pupil[i0:i1].copy()
    if blink is not None:
        vals[blink[i0:i1]] = np.nan
    vals = vals[np.isfinite(vals)]
    return float(vals.mean()) if len(vals) > 0 else None


def _window_mean_and_ratio(times: np.ndarray, pupil: np.ndarray,
                           blink: np.ndarray | None,
                           t_start: float, t_end: float) -> tuple[float | None, float]:
    """Compute mean and valid_ratio for a window."""
    i0 = int(np.searchsorted(times, t_start, side="left"))
    i1 = int(np.searchsorted(times, t_end, side="left"))
    n_total = i1 - i0
    if n_total <= 0:
        return None, 0.0
    vals = pupil[i0:i1].copy()
    valid = np.isfinite(vals)
    if blink is not None:
        valid = valid & ~blink[i0:i1]
    n_valid = valid.sum()
    ratio = n_valid / n_total
    mean_val = float(vals[valid].mean()) if n_valid > 0 else None
    return mean_val, ratio


def _empty_row(subject: str, gid: int, tib: int) -> dict:
    """Return a row with all-None metrics for a skipped trial."""
    row = {
        "subject": subject,
        "global_trial_id": gid,
        "trial_in_block": tib,
        "pre_fb_baseline_mean": None,
    }
    for name, _, _ in SUBWINDOWS:
        row[f"{name}_mean"] = None
        row[f"{name}_valid_ratio"] = 0.0
        row[f"{name}_valid"] = False
        row[f"{name}_fix_corrected"] = None
        row[f"{name}_prefb_corrected"] = None
    return row


# ── Main ──────────────────────────────────────────────────────────────────

def main() -> None:
    # Discover subjects from aligned eye_windows files
    subject_files = sorted(ALIGNED_DIR.glob("*_eye_windows.csv"))
    if not subject_files:
        print(f"ERROR: No *_eye_windows.csv files found in {ALIGNED_DIR}")
        sys.exit(1)

    # Build subject list, excluding S01 (structural anomaly), S10 (no eye data)
    exclude = {"S01", "S10"}
    subjects = []
    for f in subject_files:
        subj = canonical_subject(f.stem.replace("_eye_windows", ""))
        if subj not in exclude:
            subjects.append(subj)

    print(f"Processing {len(subjects)} subjects: {', '.join(subjects)}")

    all_rows = []
    for subj in subjects:
        print(f"  {subj} ...", end=" ", flush=True)
        try:
            rows = extract_subject(subj, subj)
            all_rows.extend(rows)
            print(f"{len(rows)} trials")
        except Exception as e:
            print(f"ERROR: {e}")
            continue

    if not all_rows:
        print("ERROR: No data extracted.")
        sys.exit(1)

    result = pd.DataFrame(all_rows)

    # Column ordering
    col_order = ["subject", "global_trial_id", "trial_in_block"]
    col_order.append("pre_fb_baseline_mean")
    for name, _, _ in SUBWINDOWS:
        col_order += [
            f"{name}_mean",
            f"{name}_valid_ratio",
            f"{name}_valid",
            f"{name}_fix_corrected",
            f"{name}_prefb_corrected",
        ]
    result = result[col_order]

    out_path = OUTPUT_DIR / "feedback_subwindows.csv"
    result.to_csv(out_path, index=False, encoding="utf-8-sig")
    print(f"\nSaved {len(result)} rows × {len(result.columns)} columns → {out_path}")

    # QC summary
    print("\n── QC Summary ──")
    for subj in subjects:
        sub = result[result["subject"] == subj]
        all_valid = sub["fb_early_valid"] & sub["fb_mid_valid"] & sub["fb_late_valid"]
        print(f"  {subj}: {all_valid.sum()}/{len(sub)} trials fully valid "
              f"(early={sub['fb_early_valid'].sum()}, mid={sub['fb_mid_valid'].sum()}, "
              f"late={sub['fb_late_valid'].sum()})")

    # Validate against original feedback_pupil_corrected (sanity check)
    _validate_extraction(result)


def _validate_extraction(result: pd.DataFrame) -> None:
    """Compare fb_full (0-2000ms mean from samples) against original feedback_pupil_corrected."""
    print("\n── Validation: comparison with original feedback window ──")
    # Compute a weighted full-window mean from our sub-windows for validation
    # (early:500ms, mid:1000ms, late:500ms → total 2000ms)
    result["_fb_full_from_samples"] = (
        result["fb_early_mean"] * 500.0 +
        result["fb_mid_mean"] * 1000.0 +
        result["fb_late_mean"] * 500.0
    ) / 2000.0

    # Load original data for comparison
    aligned = pd.read_csv(
        ROOT.parent / "alignment" / "aligned" / "aligned_eye_latents.csv",
        encoding="utf-8-sig"
    )
    merged = result.merge(
        aligned[["subject", "global_trial_id", "feedback_pupil_mean"]],
        on=["subject", "global_trial_id"], how="left"
    )
    valid = merged.dropna(subset=["_fb_full_from_samples", "feedback_pupil_mean"])
    if len(valid) > 0:
        corr = np.corrcoef(valid["_fb_full_from_samples"], valid["feedback_pupil_mean"])[0, 1]
        diff = valid["_fb_full_from_samples"] - valid["feedback_pupil_mean"]
        mad = np.median(np.abs(diff - np.median(diff)))
        print(f"  Correlation (reconstructed vs original): r = {corr:.4f}")
        print(f"  Median absolute deviation of difference: {mad:.2f} a.u.")
        if corr > 0.95:
            print("  [OK] Extraction validated against original pipeline.")
        else:
            print("  [WARN] Correlation < 0.95 — investigate discrepancy.")
    else:
        print("  (No overlapping data for validation)")

    # Drop temp column
    result.drop(columns=["_fb_full_from_samples"], inplace=True, errors="ignore")


if __name__ == "__main__":
    main()
