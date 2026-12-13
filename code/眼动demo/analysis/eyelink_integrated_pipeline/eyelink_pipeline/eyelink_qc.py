from __future__ import annotations

import re
from pathlib import Path
import numpy as np
import pandas as pd

from .config import PipelineConfig
from .pupil_preprocessing import bool_series


def parse_calibration_validation_messages(messages: pd.DataFrame, subject: str, output_dir: Path) -> pd.DataFrame:
    """Extract calibration/validation/drift messages while preserving unmatched raw rows."""
    if messages is None or messages.empty or "message" not in messages.columns:
        return pd.DataFrame()
    rows: list[dict[str, object]] = []
    unmatched: list[dict[str, object]] = []
    patterns = {
        "display_coords": re.compile(r"DISPLAY_COORDS\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)", re.I),
        "eye_used": re.compile(r"EYE_USED\s+(.*)", re.I),
        "validation_error": re.compile(r"(?:VALIDATION|VALID).*?(?:AVG|AVERAGE).*?([0-9.]+).*?(?:MAX|MAXIMUM).*?([0-9.]+)", re.I),
        "drift": re.compile(r"DRIFT|DRIFTCORRECT|DRIFT_CORR", re.I),
        "calibration": re.compile(r"CALIBRATION|CAL\b", re.I),
    }
    for row in messages.itertuples(index=False):
        text = str(getattr(row, "message"))
        time = float(getattr(row, "time", np.nan))
        matched = False
        for kind, pattern in patterns.items():
            m = pattern.search(text)
            if not m:
                continue
            matched = True
            record = {"subject": subject, "time": time, "record_type": kind, "message": text}
            if kind == "display_coords":
                record.update({"x0": int(m.group(1)), "y0": int(m.group(2)), "x1": int(m.group(3)), "y1": int(m.group(4))})
            elif kind == "validation_error":
                record.update({"average_error": safe_float(m.group(1)), "maximum_error": safe_float(m.group(2))})
            rows.append(record)
        if not matched and re.search(r"CAL|VALID|DRIFT", text, re.I):
            unmatched.append({"subject": subject, "time": time, "message": text})
    unmatched_df = pd.DataFrame(unmatched)
    if not unmatched_df.empty:
        unmatched_df.to_csv(output_dir / f"{subject}_unmatched_calibration_drift_messages.csv", index=False, encoding="utf-8-sig")
    return pd.DataFrame(rows)


def compute_trial_drift_qc(samples: pd.DataFrame, trials: pd.DataFrame, config: PipelineConfig) -> pd.DataFrame:
    rows: list[dict[str, object]] = []
    center_x, center_y = infer_screen_center(config)
    for trial in trials.itertuples(index=False):
        fix = getattr(trial, "fix_onset_time", np.nan)
        stim = getattr(trial, "stimulus_onset_time", np.nan)
        if not np.isfinite(fix):
            rows.append(base_drift_row(trial, "missing_fix_onset"))
            continue
        start = fix + config.fixation_drift_window_ms[0]
        end = min(fix + config.fixation_drift_window_ms[1], stim if np.isfinite(stim) else fix + config.fixation_drift_window_ms[1])
        mask = (samples["time"] >= start) & (samples["time"] < end)
        mask &= ~bool_series(samples.get("is_true_blink", False))
        mask &= ~bool_series(samples.get("is_blink_padded", False))
        mask &= ~bool_series(samples.get("is_missing_gaze", False))
        mask &= ~bool_series(samples.get("is_tracking_loss", False))
        chunk = samples.loc[mask]
        valid_ms = estimate_duration_ms(chunk["time"]) if not chunk.empty else 0.0
        if valid_ms < config.min_drift_window_valid_ms:
            row = base_drift_row(trial, "insufficient_valid_fixation_gaze")
            row["valid_fixation_ms"] = valid_ms
            rows.append(row)
            continue
        gx = float(chunk["gaze_x"].median())
        gy = float(chunk["gaze_y"].median())
        err_x = gx - center_x if center_x is not None else np.nan
        err_y = gy - center_y if center_y is not None else np.nan
        radial = float(np.hypot(err_x, err_y)) if np.isfinite(err_x) and np.isfinite(err_y) else np.nan
        rows.append(
            {
                "global_trial_id": getattr(trial, "global_trial_id", np.nan),
                "block_index": getattr(trial, "block_index", np.nan),
                "trial_in_block": getattr(trial, "trial_in_block", np.nan),
                "feedback_round": getattr(trial, "feedback_round", np.nan),
                "median_gaze_x": gx,
                "median_gaze_y": gy,
                "gaze_error_x_px": err_x,
                "gaze_error_y_px": err_y,
                "gaze_error_radial_px": radial,
                "gaze_error_deg": pixel_to_deg(radial, config),
                "valid_fixation_ms": valid_ms,
                "qc_drift_warning": bool(np.isfinite(radial) and radial > config.drift_warning_px),
                "qc_drift_exclusion": bool(config.drift_exclusion_px is not None and np.isfinite(radial) and radial > config.drift_exclusion_px),
                "drift_qc_reason": "",
            }
        )
    out = pd.DataFrame(rows)
    if not out.empty and "gaze_error_radial_px" in out.columns:
        out["rolling_median_radial_px"] = out["gaze_error_radial_px"].rolling(config.rolling_drift_window_trials, min_periods=3).median()
    return out


def summarize_block_drift(trial_drift: pd.DataFrame) -> pd.DataFrame:
    if trial_drift.empty:
        return pd.DataFrame()
    rows = []
    for block, group in trial_drift.groupby("block_index", dropna=False):
        x = pd.to_numeric(group["trial_in_block"], errors="coerce").to_numpy(dtype=float)
        y = pd.to_numeric(group["gaze_error_radial_px"], errors="coerce").to_numpy(dtype=float)
        valid = np.isfinite(x) & np.isfinite(y)
        slope = np.polyfit(x[valid], y[valid], 1)[0] if valid.sum() >= 3 else np.nan
        diff = np.abs(np.diff(y[valid]))
        rows.append(
            {
                "block_index": block,
                "n_trials": len(group),
                "median_radial_error_px": np.nanmedian(y) if np.isfinite(y).any() else np.nan,
                "max_radial_error_px": np.nanmax(y) if np.isfinite(y).any() else np.nan,
                "drift_slope_px_per_trial": slope,
                "max_step_change_px": np.nanmax(diff) if diff.size else np.nan,
            }
        )
    return pd.DataFrame(rows)


def gaze_pupil_confound_qc(metrics: pd.DataFrame) -> pd.DataFrame:
    rows = []
    if metrics.empty:
        return pd.DataFrame()
    for feedback_round, group in metrics.groupby("feedback_round", dropna=False):
        row = {"feedback_round": feedback_round, "n_trials": len(group)}
        for col in ["mean_gaze_x_trial", "mean_gaze_y_trial", "mean_radial_gaze_px_trial"]:
            row[col] = group[col].mean() if col in group else np.nan
        if {"mean_radial_gaze_px_trial", "feedback_500_1500_corrected_mean"}.issubset(group.columns):
            x = pd.to_numeric(group["mean_radial_gaze_px_trial"], errors="coerce")
            y = pd.to_numeric(group["feedback_500_1500_corrected_mean"], errors="coerce")
            valid = x.notna() & y.notna()
            if valid.sum() >= 3 and x.loc[valid].std() > 0 and y.loc[valid].std() > 0:
                row["corr_pupil_response_radial_gaze"] = x.loc[valid].corr(y.loc[valid])
            else:
                row["corr_pupil_response_radial_gaze"] = np.nan
        else:
            row["corr_pupil_response_radial_gaze"] = np.nan
        row["possible_gaze_position_related_pupil_confound"] = bool(
            np.isfinite(row["corr_pupil_response_radial_gaze"]) and abs(row["corr_pupil_response_radial_gaze"]) >= 0.40
        )
        rows.append(row)
    return pd.DataFrame(rows)


def infer_screen_center(config: PipelineConfig) -> tuple[float | None, float | None]:
    if config.screen_center_x is not None and config.screen_center_y is not None:
        return config.screen_center_x, config.screen_center_y
    if config.screen_width_px is not None and config.screen_height_px is not None:
        return config.screen_width_px / 2.0, config.screen_height_px / 2.0
    return None, None


def safe_float(value: object) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return np.nan


def pixel_to_deg(radial_px: float, config: PipelineConfig) -> float:
    if not np.isfinite(radial_px):
        return np.nan
    if config.monitor_width_cm is None or config.viewing_distance_cm is None or config.screen_width_px is None:
        return np.nan
    cm = radial_px * config.monitor_width_cm / config.screen_width_px
    return float(np.degrees(2 * np.arctan2(cm, 2 * config.viewing_distance_cm)))


def estimate_duration_ms(times: pd.Series) -> float:
    values = pd.to_numeric(times, errors="coerce").dropna().to_numpy(dtype=float)
    if values.size < 2:
        return 0.0
    return float(values[-1] - values[0])


def base_drift_row(trial: object, reason: str) -> dict[str, object]:
    return {
        "global_trial_id": getattr(trial, "global_trial_id", np.nan),
        "block_index": getattr(trial, "block_index", np.nan),
        "trial_in_block": getattr(trial, "trial_in_block", np.nan),
        "feedback_round": getattr(trial, "feedback_round", np.nan),
        "median_gaze_x": np.nan,
        "median_gaze_y": np.nan,
        "gaze_error_x_px": np.nan,
        "gaze_error_y_px": np.nan,
        "gaze_error_radial_px": np.nan,
        "gaze_error_deg": np.nan,
        "valid_fixation_ms": 0.0,
        "qc_drift_warning": False,
        "qc_drift_exclusion": False,
        "drift_qc_reason": reason,
    }

