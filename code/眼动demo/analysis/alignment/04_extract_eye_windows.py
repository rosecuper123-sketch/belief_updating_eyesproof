from __future__ import annotations

import argparse
import re
from pathlib import Path

import numpy as np
import pandas as pd

from config import ALIGNMENT_ROOT, AlignmentConfig


def canonical_subject(value: object) -> str:
    match = re.search(r"S(?:UB)?\s*0*(\d+)", str(value), flags=re.IGNORECASE)
    if not match:
        raise ValueError(f"Cannot parse subject ID from {value!r}")
    return f"S{int(match.group(1))}"


def load_trial_summary(subject_derivatives_dir: Path, subject: str) -> pd.DataFrame:
    csv_path = subject_derivatives_dir / f"{subject}_trial_summary.csv"
    if not csv_path.exists():
        for f in subject_derivatives_dir.glob("*_trial_summary.csv"):
            inferred = f.stem.replace("_trial_summary", "")
            if canonical_subject(inferred) == canonical_subject(subject):
                csv_path = f
                break
    if not csv_path.exists():
        raise FileNotFoundError(f"No trial summary found for {subject} in {subject_derivatives_dir}")
    df = pd.read_csv(csv_path)
    return df


def load_pupil_samples(subject_derivatives_dir: Path, subject: str) -> pd.DataFrame:
    csv_path = subject_derivatives_dir / f"{subject}_pupil_samples.csv"
    if not csv_path.exists():
        for f in subject_derivatives_dir.glob("*_pupil_samples.csv"):
            inferred = f.stem.replace("_pupil_samples", "")
            if canonical_subject(inferred) == canonical_subject(subject):
                csv_path = f
                break
    if not csv_path.exists():
        raise FileNotFoundError(f"No pupil samples found for {subject} in {subject_derivatives_dir}")
    df = pd.read_csv(csv_path)
    return df


def load_blink_events(subject_derivatives_dir: Path, subject: str) -> pd.DataFrame | None:
    for pattern in ["*_blink_events.csv", "*_blinks.csv"]:
        for f in subject_derivatives_dir.glob(pattern):
            inferred = f.stem.replace("_blink_events", "").replace("_blinks", "")
            if canonical_subject(inferred) == canonical_subject(subject):
                return pd.read_csv(f)
    return None


def window_mean(
    samples: pd.DataFrame, start_time: float, end_time: float,
    value_col: str = "pupil_size_filtered",
) -> float | None:
    mask = (samples["time"] >= start_time) & (samples["time"] < end_time)
    chunk = samples.loc[mask, value_col].dropna()
    if chunk.empty:
        return None
    return float(chunk.mean())


def window_valid_ratio(
    samples: pd.DataFrame, start_time: float, end_time: float,
    value_col: str = "pupil_size_filtered", blink_col: str = "is_blink_padded",
) -> float:
    mask = (samples["time"] >= start_time) & (samples["time"] < end_time)
    chunk = samples.loc[mask]
    if chunk.empty:
        return 0.0
    n_total = len(chunk)
    valid_mask = chunk[value_col].notna().to_numpy(dtype=bool)
    if blink_col in chunk.columns:
        valid_mask = valid_mask & ~chunk[blink_col].to_numpy(dtype=bool)
    n_valid = valid_mask.sum()
    return n_valid / n_total if n_total > 0 else 0.0


def compute_window_metrics(
    trial: pd.Series, samples: pd.DataFrame, config: AlignmentConfig,
) -> dict[str, object]:
    result: dict[str, object] = {}

    fix_time = float(trial["fix_onset_time"])
    stim_time = float(trial["stimulus_onset_time"])
    resp_time = float(trial["response_made_time"])
    fb_time = float(trial["feedback_onset_time"])

    bl_start = fix_time + config.baseline_window_ms[0]
    bl_end = fix_time + config.baseline_window_ms[1]
    result["baseline_pupil_mean"] = window_mean(samples, bl_start, bl_end)
    result["baseline_start_ms"] = config.baseline_window_ms[0]
    result["baseline_end_ms"] = config.baseline_window_ms[1]
    result["baseline_anchor"] = config.baseline_anchor
    result["baseline_valid_ratio"] = window_valid_ratio(samples, bl_start, bl_end)
    result["baseline_valid"] = result["baseline_valid_ratio"] >= config.min_baseline_valid_ratio

    if config.decision_dynamic and np.isfinite(resp_time) and resp_time > stim_time:
        rt_ms = resp_time - stim_time
        dec_start = stim_time
        dec_end = resp_time
        result["decision_pupil_mean"] = window_mean(samples, dec_start, dec_end)
        result["decision_rt_ms"] = rt_ms
        result["decision_window_type"] = "dynamic"
        result["decision_valid_ratio"] = window_valid_ratio(samples, dec_start, dec_end)
        result["decision_valid"] = result["decision_valid_ratio"] >= config.min_decision_valid_ratio
        if result["baseline_pupil_mean"] is not None and result["decision_pupil_mean"] is not None:
            result["decision_pupil_corrected"] = (
                float(result["decision_pupil_mean"]) - float(result["baseline_pupil_mean"])
            )
        else:
            result["decision_pupil_corrected"] = None
    else:
        result["decision_pupil_mean"] = None
        result["decision_rt_ms"] = None
        result["decision_window_type"] = "invalid"
        result["decision_pupil_corrected"] = None
        result["decision_valid_ratio"] = 0.0
        result["decision_valid"] = False

    if config.decision_fixed_window_ms is not None and np.isfinite(stim_time):
        fw_start = stim_time
        fw_end = stim_time + config.decision_fixed_window_ms
        result["decision_fixed_pupil_mean"] = window_mean(samples, fw_start, fw_end)
    else:
        result["decision_fixed_pupil_mean"] = None

    if np.isfinite(fb_time):
        fb_start = fb_time + config.feedback_window_ms[0]
        fb_end = fb_time + config.feedback_window_ms[1]
        result["feedback_pupil_mean"] = window_mean(samples, fb_start, fb_end)
        result["feedback_start_ms"] = config.feedback_window_ms[0]
        result["feedback_end_ms"] = config.feedback_window_ms[1]
        result["feedback_anchor"] = config.feedback_anchor
        result["feedback_valid_ratio"] = window_valid_ratio(samples, fb_start, fb_end)
        result["feedback_valid"] = result["feedback_valid_ratio"] >= config.min_feedback_valid_ratio
        if result["baseline_pupil_mean"] is not None and result["feedback_pupil_mean"] is not None:
            result["feedback_pupil_corrected"] = (
                float(result["feedback_pupil_mean"]) - float(result["baseline_pupil_mean"])
            )
        else:
            result["feedback_pupil_corrected"] = None
    else:
        result["feedback_pupil_mean"] = None
        result["feedback_pupil_corrected"] = None
        result["feedback_valid_ratio"] = 0.0
        result["feedback_valid"] = False

    trial_valid_vals = [
        v for v in [result.get("baseline_valid_ratio"), result.get("decision_valid_ratio"), result.get("feedback_valid_ratio")]
        if v is not None
    ]
    result["trial_valid_ratio"] = float(np.mean(trial_valid_vals)) if trial_valid_vals else 0.0
    result["trial_valid"] = (
        result.get("baseline_valid", False)
        and result.get("decision_valid", False)
        and result.get("feedback_valid", False)
    )

    return result


def contiguous_true_runs(mask: np.ndarray | pd.Series) -> list[tuple[int, int]]:
    arr = np.asarray(mask, dtype=bool)
    if arr.size == 0:
        return []
    changes = np.diff(np.concatenate(([False], arr, [False])).astype(int))
    starts = np.flatnonzero(changes == 1)
    ends = np.flatnonzero(changes == -1)
    return list(zip(starts, ends))


def main() -> None:
    parser = argparse.ArgumentParser(description="Extract eye-tracking windows with corrected alignment.")
    parser.add_argument("--subject", required=True, help="Subject ID (e.g., S22)")
    parser.add_argument("--derivatives-dir", type=Path, default=ALIGNMENT_ROOT.parent / "derivatives")
    parser.add_argument("--data-valid-dir", type=Path, default=ALIGNMENT_ROOT.parent / "data_valid")
    parser.add_argument("--preprocessed-dir", type=Path, default=None)
    parser.add_argument("--output-dir", type=Path, default=ALIGNMENT_ROOT / "aligned")
    args = parser.parse_args()

    subject_clean = args.subject.replace(" ", "_")
    subject_dir = args.derivatives_dir / args.subject
    if not subject_dir.exists():
        alt = args.derivatives_dir / subject_clean
        if alt.exists():
            subject_dir = alt
        elif args.preprocessed_dir is not None:
            subject_dir = args.preprocessed_dir / args.subject
        else:
            for d in args.derivatives_dir.iterdir():
                if d.is_dir() and canonical_subject(d.name) == canonical_subject(args.subject):
                    subject_dir = d
                    break

    config = AlignmentConfig(subject=args.subject)

    trial_df = load_trial_summary(subject_dir, args.subject)
    samples_df = load_pupil_samples(subject_dir, args.subject)
    blink_df = load_blink_events(subject_dir, args.subject)

    required_cols = ["fix_onset_time", "stimulus_onset_time", "response_made_time", "feedback_onset_time"]
    for col in required_cols:
        if col not in trial_df.columns:
            raise ValueError(f"Column {col} not found in trial summary")

    feedback_trials = trial_df[trial_df["block_phase"].str.lower().isin(["feedback", "res"])].copy()
    if feedback_trials.empty:
        raise ValueError("No feedback trials found")

    fb_blocks = sorted(feedback_trials["block_index"].unique())
    block_to_round = {b: r + 1 for r, b in enumerate(fb_blocks)}
    feedback_trials["feedback_round"] = feedback_trials["block_index"].map(block_to_round)

    samples_df["time"] = pd.to_numeric(samples_df["time"], errors="coerce")
    pupil_col = "pupil_size_filtered"
    if pupil_col not in samples_df.columns:
        fallbacks = ["pupil_size_clean", "pupil_size_raw"]
        for fb in fallbacks:
            if fb in samples_df.columns:
                pupil_col = fb
                break
        else:
            raise ValueError("No pupil size column found in samples")

    if pupil_col == "pupil_size_clean" or pupil_col == "pupil_size_raw":
        blink_start = pd.to_numeric(samples_df.get("blink_start_time", pd.Series(dtype=float)), errors="coerce")
        blink_end = pd.to_numeric(samples_df.get("blink_end_time", pd.Series(dtype=float)), errors="coerce")
        has_blink_cols = blink_start.notna().any() and blink_end.notna().any()
        if has_blink_cols:
            blink_mask = pd.Series(False, index=samples_df.index)
            valid = blink_start.notna() & blink_end.notna()
            for idx in samples_df.index[valid]:
                bs, be = blink_start[idx], blink_end[idx]
                blink_mask |= (samples_df["time"] >= bs - config.blink_padding_before_ms) & (samples_df["time"] <= be + config.blink_padding_after_ms)
            samples_df["is_blink_padded"] = blink_mask
        else:
            samples_df["is_blink_padded"] = False

        values = samples_df[pupil_col].to_numpy(dtype=float)
        times = samples_df["time"].to_numpy(dtype=float)
        values[~np.isfinite(values)] = np.nan
        pupil_valid = np.isfinite(values) & (values > 0) & ~samples_df.get("is_blink_padded", pd.Series(False)).to_numpy(dtype=bool)
        if pupil_valid.sum() > 10:
            median = np.nanmedian(values[pupil_valid])
            mad = np.nanmedian(np.abs(values[pupil_valid] - median))
            if np.isfinite(mad) and mad > 0:
                outlier = np.abs(values - median) > 6.0 * 1.4826 * mad
                values[outlier] = np.nan
        for gap_start, gap_end in contiguous_true_runs(~np.isfinite(values)):
            if gap_start == 0 or gap_end >= len(values):
                continue
            gap_ms = times[gap_end - 1] - times[gap_start]
            if gap_ms > 300:
                continue
            left, right = values[gap_start - 1], values[gap_end]
            if np.isfinite(left) and np.isfinite(right):
                values[gap_start:gap_end] = np.interp(
                    times[gap_start:gap_end],
                    [times[gap_start - 1], times[gap_end]],
                    [left, right]
                )
        window_size = max(3, int(round(1000.0 / max(np.median(np.diff(times)), 1) / 4.0)))
        samples_df["pupil_size_filtered"] = pd.Series(values).rolling(
            window_size, center=True, min_periods=max(3, window_size // 2)
        ).median()
    else:
        samples_df["pupil_size_filtered"] = samples_df[pupil_col]
        if "is_blink_padded" not in samples_df.columns:
            samples_df["is_blink_padded"] = False

    rows = []
    for _, trial in feedback_trials.iterrows():
        row = {
            "subject": canonical_subject(args.subject),
            "feedback_round": trial.get("feedback_round", np.nan),
            "trial_in_block": int(trial["trial_in_block"]),
            "global_trial_id": int(trial["global_trial_id"]),
            "choice": np.nan,
            "reward": np.nan,
            "fix_onset_time": trial["fix_onset_time"],
            "stimulus_onset_time": trial["stimulus_onset_time"],
            "response_made_time": trial["response_made_time"],
            "feedback_onset_time": trial["feedback_onset_time"],
            "iti_onset_time": trial.get("iti_onset_time", np.nan),
            "rt_ms": (
                float(trial["response_made_time"] - trial["stimulus_onset_time"])
                if np.isfinite(trial["response_made_time"]) and np.isfinite(trial["stimulus_onset_time"])
                else np.nan
            ),
        }
        metrics = compute_window_metrics(trial, samples_df, config)
        row.update(metrics)
        rows.append(row)

    eye_metrics = pd.DataFrame(rows)

    if blink_df is not None and not blink_df.empty:
        blink_counts = []
        for _, trial in feedback_trials.iterrows():
            t_start = float(trial["fix_onset_time"])
            t_end = float(trial["feedback_onset_time"]) + config.feedback_window_ms[1]
            b_starts = pd.to_numeric(blink_df.get("blink_start_time", pd.Series(dtype=float)), errors="coerce")
            b_ends = pd.to_numeric(blink_df.get("blink_end_time", pd.Series(dtype=float)), errors="coerce")
            overlap = ((b_starts < t_end) & (b_ends > t_start)).sum()
            blink_counts.append(int(overlap))
        eye_metrics["blink_count_trial"] = blink_counts
    else:
        eye_metrics["blink_count_trial"] = 0

    args.output_dir.mkdir(parents=True, exist_ok=True)
    out_file = args.output_dir / f"{subject_clean}_eye_windows.csv"
    tmp_file = args.output_dir / f"{subject_clean}_eye_windows.tmp"
    eye_metrics.to_csv(tmp_file, index=False, encoding="utf-8-sig")
    try:
        tmp_file.replace(out_file)
    except PermissionError:
        out_file = args.output_dir / f"{subject_clean}_eye_windows_new.csv"
        tmp_file.replace(out_file)
    print(f"Saved {len(eye_metrics)} trials for {args.subject} -> {out_file}")
    print(f"Columns: {list(eye_metrics.columns)}")


if __name__ == "__main__":
    main()
