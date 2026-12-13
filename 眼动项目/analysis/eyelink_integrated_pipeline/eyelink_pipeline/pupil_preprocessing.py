from __future__ import annotations

from dataclasses import dataclass
import numpy as np
import pandas as pd

from .config import PipelineConfig


@dataclass(slots=True)
class WindowStats:
    value: float
    total_n_samples: int
    valid_n_samples: int
    valid_ratio: float
    interpolated_n_samples: int
    interpolated_ratio: float
    blink_contaminated_n_samples: int
    tracking_loss_n_samples: int
    excluded: bool
    exclusion_reason: str


def preprocess_pupil_samples(
    pupil_df: pd.DataFrame,
    trial_df: pd.DataFrame,
    blink_events: pd.DataFrame | None,
    recording_segments: pd.DataFrame | None,
    config: PipelineConfig,
) -> pd.DataFrame:
    """Create non-destructive pupil/gaze masks, interpolate short gaps, and optionally filter."""
    out = pupil_df.copy()
    out["time"] = pd.to_numeric(out["time"], errors="coerce")
    raw_source = out["pupil_size_raw"] if "pupil_size_raw" in out.columns else out.get("pupil_size_clean")
    out["pupil_size_raw"] = pd.to_numeric(raw_source, errors="coerce")
    out["gaze_x"] = pd.to_numeric(out.get("gaze_x", np.nan), errors="coerce")
    out["gaze_y"] = pd.to_numeric(out.get("gaze_y", np.nan), errors="coerce")
    out = out.dropna(subset=["time"]).sort_values("time", kind="stable").reset_index(drop=True)

    out["is_missing_pupil"] = out["pupil_size_raw"].isna()
    out["is_zero_artifact"] = bool_series(out.get("is_zero_artifact", out["pupil_size_raw"].eq(0)))
    out["is_missing_gaze"] = out["gaze_x"].isna() | out["gaze_y"].isna()
    out["is_true_blink"] = false_series(out)
    out["is_blink_padded"] = false_series(out)
    out["is_tracking_loss"] = false_series(out)
    out["is_pupil_outlier"] = false_series(out)
    out["is_rapid_pupil_jump"] = false_series(out)
    out["is_interpolated"] = false_series(out)
    out["recording_segment_id"] = assign_recording_segment(out["time"], recording_segments)

    mark_true_blinks(out, blink_events, config)
    mark_tracking_loss(out, config)
    mark_pupil_outliers(out, config)

    invalid = out["is_missing_pupil"].copy()
    if config.pupil_zero_is_invalid:
        invalid |= out["is_zero_artifact"]
    if config.use_legacy_extreme_threshold:
        invalid |= out["pupil_size_raw"] > config.pupil_legacy_extreme_threshold
    invalid |= out["is_true_blink"] | out["is_blink_padded"] | out["is_tracking_loss"] | out["is_pupil_outlier"] | out["is_rapid_pupil_jump"]

    out["pupil_size_invalidated"] = out["pupil_size_raw"].mask(invalid)
    out["pupil_size_interpolated"] = out["pupil_size_invalidated"]
    interpolate_short_gaps(out, trial_df, config)
    out["pupil_size_filtered"] = filter_pupil(out["pupil_size_interpolated"], out["time"], config)
    return out


def false_series(df: pd.DataFrame) -> pd.Series:
    return pd.Series(False, index=df.index, dtype=bool)


def bool_series(values: object) -> pd.Series:
    s = pd.Series(values)
    if s.dtype == bool:
        return s.fillna(False)
    return pd.to_numeric(s, errors="coerce").fillna(0).astype(int).astype(bool)


def assign_recording_segment(times: pd.Series, segments: pd.DataFrame | None) -> pd.Series:
    ids = pd.Series(pd.NA, index=times.index, dtype="Int64")
    if segments is None or segments.empty or not {"segment_id", "start_time", "end_time"}.issubset(segments.columns):
        return ids
    for seg in segments.itertuples(index=False):
        mask = (times >= float(seg.start_time)) & (times <= float(seg.end_time))
        ids.loc[mask] = int(seg.segment_id)
    return ids


def mark_true_blinks(out: pd.DataFrame, blink_events: pd.DataFrame | None, config: PipelineConfig) -> None:
    if blink_events is None or blink_events.empty or not {"blink_start_time", "blink_end_time"}.issubset(blink_events.columns):
        return
    times = out["time"].to_numpy(dtype=float)
    true_mask = np.zeros(len(out), dtype=bool)
    padded_mask = np.zeros(len(out), dtype=bool)
    for event in blink_events.itertuples(index=False):
        start = float(getattr(event, "blink_start_time"))
        end = float(getattr(event, "blink_end_time"))
        if not np.isfinite(start) or not np.isfinite(end):
            continue
        true_mask |= (times >= start) & (times <= end)
        padded_mask |= (times >= start - config.blink_padding_before_ms) & (times <= end + config.blink_padding_after_ms)
    out["is_true_blink"] = true_mask
    out["is_blink_padded"] = padded_mask & ~true_mask


def mark_tracking_loss(out: pd.DataFrame, config: PipelineConfig) -> None:
    invalid_base = out["is_missing_gaze"] | out["is_missing_pupil"] | out["is_zero_artifact"]
    times = out["time"].to_numpy(dtype=float)
    mask = invalid_base.to_numpy(dtype=bool)
    long_loss = np.zeros(len(out), dtype=bool)
    for start, end in contiguous_true_runs(mask):
        duration = times[end - 1] - times[start] if end > start else 0
        if duration >= config.long_tracking_loss_ms:
            long_loss[start:end] = True
    out["is_tracking_loss"] = long_loss


def mark_pupil_outliers(out: pd.DataFrame, config: PipelineConfig) -> None:
    pupil = out["pupil_size_raw"].to_numpy(dtype=float)
    valid = np.isfinite(pupil) & (pupil > 0)
    if valid.sum() < 10:
        return
    median = np.nanmedian(pupil[valid])
    mad = np.nanmedian(np.abs(pupil[valid] - median))
    if np.isfinite(mad) and mad > 0:
        out["is_pupil_outlier"] = np.abs(pupil - median) > config.pupil_mad_multiplier * 1.4826 * mad
    times = out["time"].to_numpy(dtype=float)
    dt = np.diff(times)
    dp = np.abs(np.diff(pupil))
    jump = np.zeros(len(out), dtype=bool)
    with np.errstate(divide="ignore", invalid="ignore"):
        velocity = dp / dt
    jump[1:] = np.isfinite(velocity) & (velocity > config.pupil_velocity_threshold)
    out["is_rapid_pupil_jump"] = jump


def interpolate_short_gaps(out: pd.DataFrame, trial_df: pd.DataFrame, config: PipelineConfig) -> None:
    values = np.array(out["pupil_size_interpolated"].to_numpy(dtype=float), copy=True)
    times = out["time"].to_numpy(dtype=float)
    segment_ids = pd.to_numeric(out["recording_segment_id"], errors="coerce").to_numpy(dtype=float)
    windows = trial_df[["trial_start_time", "trial_end_time"]].dropna().to_numpy(dtype=float) if {"trial_start_time", "trial_end_time"}.issubset(trial_df.columns) else np.empty((0, 2))
    for start, end in contiguous_true_runs(~np.isfinite(values)):
        if start == 0 or end >= len(values):
            continue
        gap_ms = times[end - 1] - times[start]
        if gap_ms > config.max_interpolation_gap_ms:
            continue
        if np.isfinite(segment_ids[start - 1]) and np.isfinite(segment_ids[end]) and segment_ids[start - 1] != segment_ids[end]:
            continue
        if not same_trial_window(times[start - 1], times[end], windows):
            continue
        left = values[start - 1]
        right = values[end]
        if not np.isfinite(left) or not np.isfinite(right):
            continue
        values[start:end] = np.interp(times[start:end], [times[start - 1], times[end]], [left, right])
        out.loc[start : end - 1, "is_interpolated"] = True
    out["pupil_size_interpolated"] = values


def filter_pupil(values: pd.Series, times: pd.Series, config: PipelineConfig) -> pd.Series:
    data = pd.to_numeric(values, errors="coerce")
    if config.lowpass_cutoff_hz is None:
        return data
    dt = np.diff(times.to_numpy(dtype=float))
    dt = dt[np.isfinite(dt) & (dt > 0)]
    if dt.size == 0:
        return data
    sample_rate = 1000.0 / np.median(dt)
    window = max(1, int(round(sample_rate / max(config.lowpass_cutoff_hz, 0.1))))
    if window < 3:
        return data
    return data.rolling(window, center=True, min_periods=max(3, window // 2)).median()


def window_mean(
    samples: pd.DataFrame,
    start: float,
    end: float,
    trial_start: float,
    trial_end: float,
    min_valid_ratio: float,
    config: PipelineConfig,
    segment_id: int | None = None,
    value_col: str = "pupil_size_filtered",
) -> WindowStats:
    start = max(start, trial_start)
    end = min(end, trial_end)
    mask = (samples["time"] >= start) & (samples["time"] < end)
    if segment_id is not None and "recording_segment_id" in samples.columns:
        mask &= pd.to_numeric(samples["recording_segment_id"], errors="coerce").eq(float(segment_id))
    chunk = samples.loc[mask]
    total = len(chunk)
    if total == 0:
        return WindowStats(np.nan, 0, 0, np.nan, 0, np.nan, 0, 0, True, "no_samples")
    values = pd.to_numeric(chunk[value_col], errors="coerce")
    valid_n = int(values.notna().sum())
    interp_n = int(bool_series(chunk.get("is_interpolated", False)).sum())
    blink_n = int((bool_series(chunk.get("is_true_blink", False)) | bool_series(chunk.get("is_blink_padded", False))).sum())
    loss_n = int(bool_series(chunk.get("is_tracking_loss", False)).sum())
    valid_ratio = valid_n / total if total else np.nan
    interp_ratio = interp_n / total if total else np.nan
    reasons: list[str] = []
    if valid_ratio < min_valid_ratio:
        reasons.append(f"valid_ratio<{min_valid_ratio}")
    if interp_ratio > config.max_interpolated_ratio:
        reasons.append(f"interpolated_ratio>{config.max_interpolated_ratio}")
    excluded = bool(reasons)
    value = float(values.mean()) if not excluded and valid_n else np.nan
    return WindowStats(value, total, valid_n, valid_ratio, interp_n, interp_ratio, blink_n, loss_n, excluded, ";".join(reasons))


def contiguous_true_runs(mask: np.ndarray | pd.Series) -> list[tuple[int, int]]:
    arr = np.asarray(mask, dtype=bool)
    if arr.size == 0:
        return []
    changes = np.diff(np.concatenate(([False], arr, [False])).astype(int))
    starts = np.flatnonzero(changes == 1)
    ends = np.flatnonzero(changes == -1)
    return list(zip(starts, ends))


def same_trial_window(left_time: float, right_time: float, trial_windows: np.ndarray) -> bool:
    if trial_windows.size == 0:
        return True
    for start, end in trial_windows:
        if left_time >= start and right_time <= end:
            return True
    return False
