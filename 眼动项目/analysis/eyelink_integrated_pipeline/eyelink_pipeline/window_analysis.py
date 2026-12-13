
from __future__ import annotations

import json
import os
import tempfile
import traceback
from dataclasses import asdict, dataclass
from datetime import datetime
from pathlib import Path
from typing import Iterable

os.environ.setdefault("MPLCONFIGDIR", str(Path(tempfile.gettempdir()) / "mplconfig_codex"))

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

from .config import PipelineConfig
from .eyelink_qc import compute_trial_drift_qc, gaze_pupil_confound_qc, parse_calibration_validation_messages, summarize_block_drift
from .pupil_preprocessing import preprocess_pupil_samples, window_mean


@dataclass(slots=True)
class SubjectFiles:
    subject: str
    subject_dir: Path
    trial_csv: Path
    pupil_csv: Path
    file_summary_csv: Path | None = None
    blink_events_csv: Path | None = None
    recording_segments_csv: Path | None = None
    messages_csv: Path | None = None


@dataclass(slots=True)
class AnalysisResult:
    subject: str
    output_dir: Path
    metrics_csv: Path
    summary_csv: Path
    change_points_csv: Path
    window_definitions_csv: Path
    figure_paths: list[Path]
    metrics: pd.DataFrame
    summary: pd.DataFrame
    change_points: pd.DataFrame


@dataclass(slots=True)
class ChangePointResult:
    metric: str
    split_trial: int
    split_global_trial_id: int
    improvement_ratio: float
    single_sse: float
    piecewise_sse: float
    left_slope: float
    right_slope: float
    left_mean: float
    right_mean: float
    bootstrap_stability: float
    exploratory_candidate: bool = True


def subject_files_from_folder(subject: str, folder: Path) -> SubjectFiles:
    optional = lambda suffix: (folder / f"{subject}_{suffix}.csv") if (folder / f"{subject}_{suffix}.csv").exists() else None
    return SubjectFiles(
        subject=subject,
        subject_dir=folder,
        trial_csv=folder / f"{subject}_trial_summary.csv",
        pupil_csv=folder / f"{subject}_pupil_samples.csv",
        file_summary_csv=optional("file_summary"),
        blink_events_csv=optional("blink_events"),
        recording_segments_csv=optional("recording_segments"),
        messages_csv=optional("messages"),
    )


def find_subject_exports(derivatives_dir: Path, subject: str) -> SubjectFiles:
    derivatives_dir = Path(derivatives_dir)
    candidates = [derivatives_dir]
    if derivatives_dir.name != subject:
        candidates.insert(0, derivatives_dir / subject)
    for folder in candidates:
        if not folder.exists():
            continue
        if (folder / f"{subject}_trial_summary.csv").exists() and (folder / f"{subject}_pupil_samples.csv").exists():
            return subject_files_from_folder(subject, folder)
        for trial_csv in sorted(folder.glob("*_trial_summary.csv")):
            inferred = trial_csv.name[: -len("_trial_summary.csv")]
            if subject != "auto" and subject != inferred:
                continue
            if (folder / f"{inferred}_pupil_samples.csv").exists():
                return subject_files_from_folder(inferred, folder)
    raise FileNotFoundError(f"Could not find trial/pupil exports for {subject} under {derivatives_dir}")


def discover_subjects(derivatives_dir: Path) -> list[str]:
    derivatives_dir = Path(derivatives_dir)
    if not derivatives_dir.exists():
        return []
    subjects: list[str] = []
    for folder in sorted(p for p in derivatives_dir.iterdir() if p.is_dir()):
        subject = folder.name
        if (folder / f"{subject}_trial_summary.csv").exists() and (folder / f"{subject}_pupil_samples.csv").exists():
            subjects.append(subject)
    return subjects


def discover_subjects_from_data(data_dir: Path) -> list[str]:
    return sorted(path.stem for path in Path(data_dir).glob("*.edf"))


def has_completed_window_analysis(subject_dir: Path, subject: str, output_folder_name: str, expected_trials: int) -> bool:
    output_dir = Path(subject_dir) / output_folder_name
    required = [
        output_dir / f"{subject}_trial_pupil_metrics.csv",
        output_dir / f"{subject}_trial_blink_metrics.csv",
        output_dir / f"{subject}_trial_qc.csv",
        output_dir / f"{subject}_analysis_manifest.json",
    ]
    return all(path.exists() and path.stat().st_size > 0 for path in required)


def normalize_phase_label(value: object) -> str:
    text = str(value).strip().lower()
    if text in {"feedback", "res", "response"}:
        return "feedback"
    if text in {"no_feedback", "no feedback", "nores", "no_response", "noresponse"}:
        return "no_feedback"
    return text or "unknown"


def infer_blocks(phase: pd.Series) -> tuple[pd.Series, pd.Series]:
    block_index: list[int] = []
    trial_in_block: list[int] = []
    current_block = 0
    current_trial = 0
    previous_phase: str | None = None
    for value in phase.fillna("unknown").astype(str):
        if previous_phase is None or value != previous_phase:
            current_block += 1
            current_trial = 1
        else:
            current_trial += 1
        block_index.append(current_block)
        trial_in_block.append(current_trial)
        previous_phase = value
    return pd.Series(block_index, dtype="Int64"), pd.Series(trial_in_block, dtype="Int64")


def normalize_trial_table(df: pd.DataFrame, subject: str) -> pd.DataFrame:
    out = df.copy()
    out["source_file"] = out.get("source_file", subject)
    out["raw_trial_id"] = out["trial_id"] if "trial_id" in out.columns else pd.Series(np.arange(1, len(out) + 1), dtype="Int64")
    if "trial_sequence" not in out.columns:
        out["trial_sequence"] = np.arange(1, len(out) + 1)
    if "global_trial_id" not in out.columns:
        raw = pd.to_numeric(out["raw_trial_id"], errors="coerce")
        out["global_trial_id"] = raw.astype("Int64") if raw.notna().sum() == len(out) and raw.nunique(dropna=True) == len(out) else out["trial_sequence"].astype("Int64")
    if "block_phase" not in out.columns:
        out["block_phase"] = out.get("phase_label", "unknown")
    out["block_phase"] = out["block_phase"].map(normalize_phase_label)
    if "phase_label" not in out.columns:
        out["phase_label"] = out["block_phase"]
    if "block_index" not in out.columns or out["block_index"].isna().all():
        out["block_index"], fallback = infer_blocks(out["block_phase"])
        if "trial_in_block" not in out.columns:
            out["trial_in_block"] = fallback
    if "trial_in_block" not in out.columns or out["trial_in_block"].isna().all():
        _, out["trial_in_block"] = infer_blocks(out["block_phase"])
    for col in ["trial_sequence", "global_trial_id", "block_index", "trial_in_block", "trial_start_time", "trial_end_time", "stimulus_onset_time", "response_made_time", "feedback_onset_time", "iti_onset_time", "trial_result_time", "fix_onset_time"]:
        if col in out.columns:
            out[col] = pd.to_numeric(out[col], errors="coerce")
    if "trial_end_time" not in out.columns:
        out["trial_end_time"] = out.get("iti_onset_time", np.nan)
    return out.sort_values(["block_index", "trial_in_block", "trial_sequence"], kind="stable").reset_index(drop=True)


def select_feedback_trials(trial_df: pd.DataFrame, config: PipelineConfig) -> tuple[pd.DataFrame, pd.DataFrame]:
    feedback = trial_df.loc[trial_df["block_phase"] == "feedback"].copy()
    if feedback.empty:
        raise ValueError("No feedback trials found in trial summary")
    feedback_blocks = sorted(int(x) for x in pd.unique(feedback["block_index"].dropna()))
    block_qc_rows: list[dict[str, object]] = []
    errors: list[str] = []
    if len(feedback_blocks) != config.expected_feedback_blocks:
        errors.append(f"expected {config.expected_feedback_blocks} feedback blocks, found {len(feedback_blocks)}: {feedback_blocks}")
    parts: list[pd.DataFrame] = []
    offset = 0
    for feedback_round, block_index in enumerate(feedback_blocks, start=1):
        block_df = feedback.loc[feedback["block_index"] == block_index].sort_values(["trial_in_block", "trial_sequence"], kind="stable").copy()
        trial_numbers = pd.to_numeric(block_df["trial_in_block"], errors="coerce").dropna().astype(int)
        expected = list(range(1, config.expected_feedback_trials_per_block + 1))
        actual = trial_numbers.tolist()
        duplicated = trial_numbers.duplicated().any()
        count_ok = len(block_df) == config.expected_feedback_trials_per_block
        starts_at_one = bool(len(actual) > 0 and actual[0] == 1)
        continuous = actual == expected
        missing = sorted(set(expected) - set(actual))
        extra = sorted(set(actual) - set(expected))
        reason = []
        if not count_ok:
            reason.append(f"trial_count={len(block_df)} expected={config.expected_feedback_trials_per_block}")
        if duplicated:
            reason.append("duplicate trial_in_block")
        if not starts_at_one:
            reason.append("trial_in_block does not start at 1")
        if missing:
            reason.append(f"missing={missing[:10]}")
        if extra:
            reason.append(f"extra={extra[:10]}")
        if not continuous and not reason:
            reason.append("non-continuous trial_in_block")
        block_qc_rows.append({"feedback_round": feedback_round, "block_index": block_index, "n_trials": len(block_df), "expected_trials": config.expected_feedback_trials_per_block, "starts_at_one": starts_at_one, "continuous_1_to_expected": continuous, "has_duplicate_trial_in_block": duplicated, "qc_block_trial_count_ok": count_ok, "qc_warning": "; ".join(reason)})
        if reason:
            errors.append(f"feedback block {block_index}: {'; '.join(reason)}")
        block_df["feedback_round"] = feedback_round
        block_df["trial_index_across_rounds"] = np.arange(len(block_df)) + 1 + offset
        offset += len(block_df)
        parts.append(block_df)
    block_qc = pd.DataFrame(block_qc_rows)
    if errors and config.strict_feedback_trial_count:
        raise ValueError("Invalid feedback trial structure: " + " | ".join(errors))
    selected = pd.concat(parts, ignore_index=True).sort_values(["feedback_round", "trial_in_block"], kind="stable")
    return selected.reset_index(drop=True), block_qc


def load_optional_csv(path: Path | None) -> pd.DataFrame | None:
    if path is None or not path.exists():
        return None
    return pd.read_csv(path)

def compute_trial_metrics(selected_trials: pd.DataFrame, samples: pd.DataFrame, blink_events: pd.DataFrame | None, config: PipelineConfig) -> tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame]:
    pupil_rows: list[dict[str, object]] = []
    blink_rows: list[dict[str, object]] = []
    qc_rows: list[dict[str, object]] = []
    for row in selected_trials.itertuples(index=False):
        trial_start = float(row.trial_start_time)
        trial_end = float(row.trial_end_time if np.isfinite(row.trial_end_time) else row.iti_onset_time)
        segment_id = dominant_segment(samples, trial_start, trial_end)
        trial_mask = (samples["time"] >= trial_start) & (samples["time"] <= trial_end)
        if segment_id is not None:
            trial_mask &= pd.to_numeric(samples["recording_segment_id"], errors="coerce").eq(float(segment_id))
        trial_samples = samples.loc[trial_mask]
        trial_valid = pd.to_numeric(trial_samples["pupil_size_filtered"], errors="coerce").notna()
        trial_total = len(trial_samples)
        trial_valid_ratio = trial_valid.mean() if trial_total else np.nan
        stim = float(row.stimulus_onset_time)
        feedback = float(row.feedback_onset_time)
        pre = window_mean(samples, stim + config.stimulus_baseline_ms[0], stim + config.stimulus_baseline_ms[1], trial_start, trial_end, config.min_baseline_valid_ratio, config, segment_id)
        fb_base = window_mean(samples, feedback + config.feedback_baseline_ms[0], feedback + config.feedback_baseline_ms[1], trial_start, trial_end, config.min_baseline_valid_ratio, config, segment_id)
        legacy_post = window_mean(samples, feedback, feedback + 500, trial_start, trial_end, config.min_response_valid_ratio, config, segment_id)
        pupil_record = base_trial_record(row)
        pupil_record.update(prefix_stats("baseline_1000ms", pre))
        pupil_record.update(prefix_stats("feedback_baseline", fb_base))
        pupil_record.update(prefix_stats("post_result_500ms", legacy_post))
        pupil_record["baseline_1000ms_mean_pupil"] = pre.value
        pupil_record["post_result_500ms_mean_pupil"] = legacy_post.value
        pupil_record["delta_result_minus_baseline"] = legacy_post.value - pre.value if np.isfinite(pre.value) and np.isfinite(legacy_post.value) else np.nan
        rt_ms = float(row.response_made_time - row.stimulus_onset_time) if np.isfinite(row.response_made_time) and np.isfinite(row.stimulus_onset_time) else np.nan
        if np.isfinite(rt_ms) and rt_ms > 0:
            decision_stat = window_mean(samples, stim, stim + rt_ms, trial_start, trial_end, config.min_response_valid_ratio, config, segment_id)
            pupil_record.update(prefix_stats("decision_dynamic", decision_stat))
            pupil_record["decision_dynamic_raw_mean"] = decision_stat.value
            pupil_record["decision_dynamic_rt_ms"] = rt_ms
            pupil_record["decision_dynamic_corrected_mean"] = decision_stat.value - pre.value if np.isfinite(decision_stat.value) and np.isfinite(pre.value) else np.nan
        else:
            for field in ["decision_dynamic_mean", "decision_dynamic_raw_mean", "decision_dynamic_rt_ms", "decision_dynamic_corrected_mean",
                          "decision_dynamic_total_n_samples", "decision_dynamic_valid_n_samples", "decision_dynamic_valid_ratio",
                          "decision_dynamic_interpolated_n_samples", "decision_dynamic_interpolated_ratio",
                          "decision_dynamic_blink_contaminated_n_samples", "decision_dynamic_tracking_loss_n_samples",
                          "decision_dynamic_excluded", "decision_dynamic_exclusion_reason"]:
                pupil_record[field] = np.nan
            pupil_record["decision_dynamic_rt_ms"] = rt_ms
        for start_ms, end_ms in config.feedback_response_windows_ms:
            stat = window_mean(samples, feedback + start_ms, feedback + end_ms, trial_start, trial_end, config.min_response_valid_ratio, config, segment_id)
            key = f"feedback_{start_ms}_{end_ms}"
            pupil_record.update(prefix_stats(key, stat))
            pupil_record[f"{key}_raw_mean"] = stat.value
            pupil_record[f"{key}_corrected_mean"] = stat.value - fb_base.value if np.isfinite(stat.value) and np.isfinite(fb_base.value) else np.nan
        add_feedback_epoch_metrics(pupil_record, samples, feedback, trial_start, trial_end, fb_base.value, config, segment_id)
        add_trial_gaze_metrics(pupil_record, trial_samples, config)
        pupil_rows.append(pupil_record)
        blink_rows.append(compute_blink_record(row, blink_events, trial_start, trial_end, feedback, config))
        qc_rows.append({**base_trial_record(row), "trial_total_n_samples": trial_total, "trial_valid_n_samples": int(trial_valid.sum()), "trial_valid_ratio": trial_valid_ratio, "trial_interpolated_ratio": bool_mean(trial_samples.get("is_interpolated", False)), "trial_tracking_loss_samples": int(pd.Series(trial_samples.get("is_tracking_loss", False)).sum()), "exclude_trial": bool((not np.isfinite(trial_valid_ratio)) or trial_valid_ratio < config.min_trial_valid_ratio or pre.excluded or fb_base.excluded), "exclusion_reason": ";".join(x for x in [pre.exclusion_reason, fb_base.exclusion_reason, "low_trial_valid_ratio" if np.isfinite(trial_valid_ratio) and trial_valid_ratio < config.min_trial_valid_ratio else ""] if x)})
    pupil_metrics = pd.DataFrame(pupil_rows)
    blink_metrics = pd.DataFrame(blink_rows)
    if not blink_metrics.empty:
        for round_id, group in blink_metrics.groupby("feedback_round"):
            duration_min = group["trial_observed_duration_ms"].sum() / 60000.0
            rate = group["true_blink_count"].sum() / duration_min if duration_min > 0 else np.nan
            blink_metrics.loc[group.index, "block_blink_rate_per_min"] = rate
    return pupil_metrics, blink_metrics, pd.DataFrame(qc_rows)


def base_trial_record(row: object) -> dict[str, object]:
    return {"source_file": getattr(row, "source_file", ""), "feedback_round": int(getattr(row, "feedback_round")), "trial_index_across_rounds": int(getattr(row, "trial_index_across_rounds")), "block_index": int(getattr(row, "block_index")), "trial_in_block": int(getattr(row, "trial_in_block")), "trial_sequence": int(getattr(row, "trial_sequence")), "raw_trial_id": getattr(row, "raw_trial_id", np.nan), "global_trial_id": int(getattr(row, "global_trial_id")), "trial_start_time": float(getattr(row, "trial_start_time")), "trial_end_time": float(getattr(row, "trial_end_time")), "stimulus_onset_time": float(getattr(row, "stimulus_onset_time")), "response_made_time": float(getattr(row, "response_made_time")), "feedback_onset_time": float(getattr(row, "feedback_onset_time")), "iti_onset_time": float(getattr(row, "iti_onset_time")), "rt_ms": float(getattr(row, "response_made_time") - getattr(row, "stimulus_onset_time"))}


def prefix_stats(prefix: str, stat: object) -> dict[str, object]:
    return {f"{prefix}_mean": stat.value, f"{prefix}_total_n_samples": stat.total_n_samples, f"{prefix}_valid_n_samples": stat.valid_n_samples, f"{prefix}_valid_ratio": stat.valid_ratio, f"{prefix}_interpolated_n_samples": stat.interpolated_n_samples, f"{prefix}_interpolated_ratio": stat.interpolated_ratio, f"{prefix}_blink_contaminated_n_samples": stat.blink_contaminated_n_samples, f"{prefix}_tracking_loss_n_samples": stat.tracking_loss_n_samples, f"{prefix}_excluded": stat.excluded, f"{prefix}_exclusion_reason": stat.exclusion_reason}


def add_feedback_epoch_metrics(record: dict[str, object], samples: pd.DataFrame, feedback: float, trial_start: float, trial_end: float, baseline: float, config: PipelineConfig, segment_id: int | None) -> None:
    start = max(feedback + config.feedback_epoch_ms[0], trial_start)
    end = min(feedback + config.feedback_epoch_ms[1], trial_end)
    mask = (samples["time"] >= start) & (samples["time"] < end)
    if segment_id is not None:
        mask &= pd.to_numeric(samples["recording_segment_id"], errors="coerce").eq(float(segment_id))
    chunk = samples.loc[mask]
    values = pd.to_numeric(chunk["pupil_size_filtered"], errors="coerce")
    rel = pd.to_numeric(chunk["time"], errors="coerce") - feedback
    corrected = values - baseline if np.isfinite(baseline) else values * np.nan
    if corrected.notna().any():
        idx = corrected.idxmax()
        record["feedback_peak_dilation"] = float(corrected.loc[idx])
        record["feedback_peak_latency_ms"] = float(rel.loc[idx])
        valid = corrected.notna() & rel.notna()
        record["feedback_auc"] = float(np.trapz(corrected.loc[valid], rel.loc[valid])) if valid.sum() >= 2 else np.nan
    else:
        record["feedback_peak_dilation"] = np.nan
        record["feedback_peak_latency_ms"] = np.nan
        record["feedback_auc"] = np.nan


def add_trial_gaze_metrics(record: dict[str, object], trial_samples: pd.DataFrame, config: PipelineConfig) -> None:
    gx = pd.to_numeric(trial_samples.get("gaze_x", np.nan), errors="coerce")
    gy = pd.to_numeric(trial_samples.get("gaze_y", np.nan), errors="coerce")
    record["mean_gaze_x_trial"] = gx.mean()
    record["mean_gaze_y_trial"] = gy.mean()
    if config.screen_center_x is not None and config.screen_center_y is not None:
        record["mean_radial_gaze_px_trial"] = np.hypot(gx - config.screen_center_x, gy - config.screen_center_y).mean()
    else:
        record["mean_radial_gaze_px_trial"] = np.nan


def compute_blink_record(row: object, blink_events: pd.DataFrame | None, trial_start: float, trial_end: float, feedback: float, config: PipelineConfig) -> dict[str, object]:
    record = base_trial_record(row)
    record["trial_observed_duration_ms"] = max(trial_end - trial_start, 0.0)
    if blink_events is None or blink_events.empty or not {"blink_start_time", "blink_end_time"}.issubset(blink_events.columns):
        record.update({"true_blink_count": 0, "true_blink_duration_ms": 0.0, "blink_present": 0, "blink_onset_count": 0, "blink_overlap_count": 0, "blink_rate_trial_per_min": np.nan})
    else:
        starts = pd.to_numeric(blink_events["blink_start_time"], errors="coerce")
        ends = pd.to_numeric(blink_events["blink_end_time"], errors="coerce")
        overlap = (starts < trial_end) & (ends > trial_start)
        onset = (starts >= trial_start) & (starts <= trial_end)
        overlap_dur = np.minimum(ends[overlap], trial_end) - np.maximum(starts[overlap], trial_start)
        count = int(overlap.sum())
        dur = float(overlap_dur.clip(lower=0).sum()) if count else 0.0
        record.update({"true_blink_count": count, "true_blink_duration_ms": dur, "blink_present": int(count > 0), "blink_onset_count": int(onset.sum()), "blink_overlap_count": count, "blink_rate_trial_per_min": count / (record["trial_observed_duration_ms"] / 60000.0) if record["trial_observed_duration_ms"] > 0 else np.nan})
        for start_ms, end_ms in config.feedback_response_windows_ms:
            w_start, w_end = feedback + start_ms, feedback + end_ms
            w_overlap = (starts < w_end) & (ends > w_start)
            record[f"feedback_{start_ms}_{end_ms}_blink_probability"] = int(w_overlap.any())
    return record


def dominant_segment(samples: pd.DataFrame, start: float, end: float) -> int | None:
    if "recording_segment_id" not in samples.columns:
        return None
    chunk = samples.loc[(samples["time"] >= start) & (samples["time"] <= end), "recording_segment_id"].dropna()
    if chunk.empty:
        return None
    return int(chunk.mode().iloc[0])


def bool_mean(values: object) -> float:
    s = pd.Series(values)
    if s.empty:
        return np.nan
    return pd.to_numeric(s, errors="coerce").fillna(0).astype(bool).mean()

def metric_columns() -> list[tuple[str, str]]:
    return [
        ("baseline_1000ms_mean_pupil", "Baseline 1000 ms pupil"),
        ("decision_dynamic_corrected_mean", "Decision dynamic pupil (corrected)"),
        ("feedback_0_500_corrected_mean", "Feedback 0-500 ms pupil (corrected)"),
        ("feedback_0_2000_corrected_mean", "Feedback 0-2000 ms pupil (corrected)"),
        ("feedback_500_1500_corrected_mean", "Feedback 500-1500 ms pupil (corrected)"),
        ("feedback_peak_dilation", "Feedback peak dilation"),
    ]


def fit_line(x: np.ndarray, y: np.ndarray) -> tuple[float, float, float]:
    valid = np.isfinite(x) & np.isfinite(y)
    x = x[valid]
    y = y[valid]
    if x.size < 2:
        return 0.0, float(np.nanmean(y)) if y.size else np.nan, 0.0
    slope, intercept = np.polyfit(x, y, 1)
    pred = slope * x + intercept
    return float(slope), float(intercept), float(np.sum((y - pred) ** 2))


def best_change_point(df: pd.DataFrame, metric: str, config: PipelineConfig) -> ChangePointResult:
    data = df[["trial_in_block", "global_trial_id", metric]].dropna()
    if data.empty:
        raise ValueError(f"No valid rows for change-point metric {metric}")
    x = data["trial_in_block"].to_numpy(dtype=float)
    y = data[metric].to_numpy(dtype=float)
    _, _, single_sse = fit_line(x, y)
    n_trials = int(np.nanmax(x))
    best: ChangePointResult | None = None
    for split in range(config.min_segment_trials, n_trials - config.min_segment_trials + 1):
        left = data["trial_in_block"] <= split
        right = data["trial_in_block"] > split
        if left.sum() < config.min_segment_trials or right.sum() < config.min_segment_trials:
            continue
        left_slope, _, left_sse = fit_line(data.loc[left, "trial_in_block"].to_numpy(float), data.loc[left, metric].to_numpy(float))
        right_slope, _, right_sse = fit_line(data.loc[right, "trial_in_block"].to_numpy(float), data.loc[right, metric].to_numpy(float))
        piecewise_sse = left_sse + right_sse
        improvement = (single_sse - piecewise_sse) / single_sse if single_sse > 0 else 0.0
        split_ids = data.loc[data["trial_in_block"] <= split, "global_trial_id"]
        candidate = ChangePointResult(metric, split, int(split_ids.iloc[-1]), float(improvement), float(single_sse), float(piecewise_sse), float(left_slope), float(right_slope), float(data.loc[left, metric].mean()), float(data.loc[right, metric].mean()), np.nan)
        if best is None or candidate.improvement_ratio > best.improvement_ratio:
            best = candidate
    if best is None:
        raise ValueError(f"Could not fit change point for {metric}")
    best.bootstrap_stability = bootstrap_change_stability(data, metric, best.split_trial, config)
    return best


def bootstrap_change_stability(data: pd.DataFrame, metric: str, split: int, config: PipelineConfig) -> float:
    rng = np.random.default_rng(config.random_seed)
    candidates = []
    for _ in range(config.change_point_bootstrap_iterations):
        boot = data.sample(frac=1.0, replace=True, random_state=int(rng.integers(0, 2**31 - 1))).sort_values("trial_in_block")
        try:
            candidates.append(best_change_point_no_bootstrap(boot, metric, config))
        except ValueError:
            continue
    if not candidates:
        return np.nan
    return float(np.mean(np.abs(np.asarray(candidates) - split) <= 3))


def best_change_point_no_bootstrap(data: pd.DataFrame, metric: str, config: PipelineConfig) -> int:
    x = data["trial_in_block"].to_numpy(dtype=float)
    y = data[metric].to_numpy(dtype=float)
    _, _, single_sse = fit_line(x, y)
    best_split, best_improvement = None, -np.inf
    n_trials = int(np.nanmax(x))
    for split in range(config.min_segment_trials, n_trials - config.min_segment_trials + 1):
        left = data["trial_in_block"] <= split
        right = data["trial_in_block"] > split
        if left.sum() < config.min_segment_trials or right.sum() < config.min_segment_trials:
            continue
        _, _, left_sse = fit_line(data.loc[left, "trial_in_block"].to_numpy(float), data.loc[left, metric].to_numpy(float))
        _, _, right_sse = fit_line(data.loc[right, "trial_in_block"].to_numpy(float), data.loc[right, metric].to_numpy(float))
        improvement = (single_sse - left_sse - right_sse) / single_sse if single_sse > 0 else 0.0
        if improvement > best_improvement:
            best_split, best_improvement = split, improvement
    if best_split is None:
        raise ValueError("no split")
    return int(best_split)


def summarize_rounds(pupil_metrics: pd.DataFrame, blink_metrics: pd.DataFrame) -> pd.DataFrame:
    merged = pupil_metrics.merge(blink_metrics[["global_trial_id", "true_blink_count", "blink_present", "block_blink_rate_per_min"]], on="global_trial_id", how="left")
    rows = []
    for feedback_round, group in merged.groupby("feedback_round", sort=True):
        row = {"feedback_round": int(feedback_round), "n_trials": len(group)}
        for col, _ in metric_columns():
            row[f"{col}_mean"] = group[col].mean() if col in group else np.nan
        row["true_blink_count_sum"] = group["true_blink_count"].sum()
        row["blink_probability_mean"] = group["blink_present"].mean()
        row["block_blink_rate_per_min"] = group["block_blink_rate_per_min"].dropna().iloc[0] if group["block_blink_rate_per_min"].notna().any() else np.nan
        rows.append(row)
    return pd.DataFrame(rows)


def smooth_series(y: np.ndarray, window: int) -> np.ndarray:
    window = max(3, int(window))
    return pd.Series(y).rolling(window, center=True, min_periods=max(3, window // 2)).mean().to_numpy()


def set_tight_y_axis(ax: plt.Axes, values: Iterable[np.ndarray]) -> None:
    vals = [np.asarray(v, dtype=float) for v in values if len(v)]
    if not vals:
        return
    all_values = np.concatenate(vals)
    all_values = all_values[np.isfinite(all_values)]
    if all_values.size < 3:
        return
    low, high = np.nanpercentile(all_values, [5, 95])
    if not np.isfinite(low) or not np.isfinite(high) or low == high:
        low, high = float(np.nanmin(all_values)), float(np.nanmax(all_values))
    pad = max((high - low) * 0.18, 1.0)
    ax.set_ylim(low - pad, high + pad)
    ax.yaxis.set_major_locator(plt.MaxNLocator(nbins=7))


def plot_metric_sequences(metrics: pd.DataFrame, blink_metrics: pd.DataFrame, out_path: Path, smooth_trials: int, title_prefix: str) -> None:
    colors = {1: "#0072B2", 2: "#D55E00"}
    fig, axes = plt.subplots(3, 2, figsize=(13, 10), constrained_layout=True)
    cols = metric_columns() + [("true_blink_count", "True blink count"), ("blink_present", "Blink probability")]
    merged = metrics.merge(blink_metrics[["global_trial_id", "true_blink_count", "blink_present"]], on="global_trial_id", how="left")
    for ax, (col, title) in zip(axes.ravel(), cols):
        plotted = []
        for feedback_round in sorted(merged["feedback_round"].dropna().unique()):
            df = merged[merged["feedback_round"] == feedback_round].sort_values("trial_in_block")
            x = df["trial_in_block"].to_numpy(dtype=int)
            y = pd.to_numeric(df[col], errors="coerce").to_numpy(dtype=float)
            plotted.append(y)
            ax.plot(x, y, color=colors.get(int(feedback_round), "#555555"), alpha=0.22, linewidth=0.9)
            ax.plot(x, smooth_series(y, smooth_trials), color=colors.get(int(feedback_round), "#555555"), linewidth=2.2, label=f"Feedback round {int(feedback_round)}")
        ax.set_title(title)
        ax.set_xlabel("Trial within feedback block")
        ax.set_ylabel(title)
        set_tight_y_axis(ax, plotted)
        ax.spines["top"].set_visible(False)
        ax.spines["right"].set_visible(False)
    axes[0, 0].legend(frameon=False, loc="best")
    fig.suptitle(f"{title_prefix}: trial-wise feedback metrics", fontsize=14)
    fig.savefig(out_path, dpi=220)
    plt.close(fig)

def plot_qc_figures(subject: str, output_dir: Path, samples: pd.DataFrame, pupil_metrics: pd.DataFrame, blink_metrics: pd.DataFrame, trial_qc: pd.DataFrame, drift: pd.DataFrame, config: PipelineConfig) -> list[Path]:
    paths: list[Path] = []
    smooth_trials = getattr(config, "smooth_trials", 9)
    if not samples.empty:
        sample = samples.iloc[: min(len(samples), 10000)]
        p = output_dir / f"{subject}_pupil_raw_preprocessed_example.png"
        fig, ax = plt.subplots(figsize=(12, 4), constrained_layout=True)
        rel = sample["time"] - sample["time"].iloc[0]
        ax.plot(rel, sample["pupil_size_raw"], color="#999999", lw=0.8, label="raw")
        ax.plot(rel, sample["pupil_size_filtered"], color="#0072B2", lw=1.2, label="filtered")
        ax.scatter(rel[sample["is_true_blink"]], sample.loc[sample["is_true_blink"], "pupil_size_raw"], s=6, color="#D55E00", label="true blink")
        ax.scatter(rel[sample["is_blink_padded"]], sample.loc[sample["is_blink_padded"], "pupil_size_raw"], s=4, color="#E69F00", label="blink padding")
        ax.set_xlabel("Time from plotted segment start (ms)")
        ax.set_ylabel("Pupil size")
        ax.legend(frameon=False)
        fig.savefig(p, dpi=220)
        plt.close(fig)
        paths.append(p)
    p = output_dir / f"{subject}_trial_sample_validity.png"
    fig, ax = plt.subplots(figsize=(10, 4), constrained_layout=True)
    x = trial_qc["trial_index_across_rounds"]
    ax.plot(x, trial_qc["trial_valid_ratio"], label="valid ratio")
    ax.plot(x, trial_qc["trial_interpolated_ratio"], label="interpolated ratio")
    ax.axhline(config.min_trial_valid_ratio, color="#D55E00", ls="--", lw=1)
    ax.set_xlabel("Feedback trial sequence")
    ax.set_ylabel("Ratio")
    ax.legend(frameon=False)
    fig.savefig(p, dpi=220)
    plt.close(fig)
    paths.append(p)
    if not drift.empty and "gaze_error_radial_px" in drift:
        p = output_dir / f"{subject}_central_gaze_drift.png"
        fig, ax = plt.subplots(figsize=(10, 4), constrained_layout=True)
        x_drift = drift["trial_index_across_rounds"] if "trial_index_across_rounds" in drift else np.arange(1, len(drift) + 1)
        ax.plot(x_drift, drift["gaze_error_radial_px"], marker="o", ms=3, lw=1)
        ax.axhline(config.drift_warning_px, color="#D55E00", ls="--", lw=1)
        ax.set_xlabel("Feedback trial sequence")
        ax.set_ylabel("Central gaze drift (px)")
        fig.savefig(p, dpi=220)
        plt.close(fig)
        paths.append(p)
    p = output_dir / f"{subject}_window_metric_sequences.png"
    plot_metric_sequences(pupil_metrics, blink_metrics, p, smooth_trials, subject)
    paths.append(p)
    p = output_dir / f"{subject}_blink_rate_block_comparison.png"
    fig, ax = plt.subplots(figsize=(6, 4), constrained_layout=True)
    block_rates = blink_metrics.groupby("feedback_round")["block_blink_rate_per_min"].first()
    ax.bar(block_rates.index.astype(str), block_rates.values, color=["#0072B2", "#D55E00"][: len(block_rates)])
    ax.set_xlabel("Feedback round")
    ax.set_ylabel("Block-level blinks/min")
    fig.savefig(p, dpi=220)
    plt.close(fig)
    paths.append(p)
    return paths


def write_manifest(path: Path, subject: str, files: SubjectFiles, config: PipelineConfig, extra: dict[str, object]) -> None:
    manifest = {"subject": subject, "run_time": datetime.now().isoformat(timespec="seconds"), "python_analysis_version": config.python_analysis_version, "config_hash": config.config_hash(), "config": config.to_manifest_dict(), "source_exports": {k: str(v) if isinstance(v, Path) else None for k, v in asdict(files).items()}, **extra}
    if files.file_summary_csv and files.file_summary_csv.exists():
        manifest["file_summary"] = pd.read_csv(files.file_summary_csv).to_dict(orient="records")[:1]
    path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2, default=str), encoding="utf-8")


def window_definitions(config: PipelineConfig) -> pd.DataFrame:
    rows = [
        {"window": "baseline_1000ms", "anchor": "stimulus_onset_time", "start_ms": config.stimulus_baseline_ms[0], "end_ms": config.stimulus_baseline_ms[1]},
        {"window": "decision_dynamic", "anchor": "stimulus_onset_time", "start_ms": 0, "end_ms": "RT_ms"},
        {"window": "feedback_baseline", "anchor": "feedback_onset_time", "start_ms": config.feedback_baseline_ms[0], "end_ms": config.feedback_baseline_ms[1]},
        {"window": "feedback_epoch", "anchor": "feedback_onset_time", "start_ms": config.feedback_epoch_ms[0], "end_ms": config.feedback_epoch_ms[1]},
    ]
    rows.extend({"window": f"feedback_{a}_{b}", "anchor": "feedback_onset_time", "start_ms": a, "end_ms": b} for a, b in config.feedback_response_windows_ms)
    return pd.DataFrame(rows)


def analyze_subject_windows(
    derivatives_dir: Path,
    subject: str,
    output_dir: Path | None = None,
    config: PipelineConfig | None = None,
    first_n_trials: int | None = None,
    pre_window_ms: tuple[int, int] | None = None,
    post_window_ms: tuple[int, int] | None = None,
    smooth_trials: int | None = None,
) -> AnalysisResult:
    config = config or PipelineConfig(derivatives_dir=Path(derivatives_dir))
    if first_n_trials is not None:
        config.expected_feedback_trials_per_block = first_n_trials
    if pre_window_ms is not None:
        config.stimulus_baseline_ms = pre_window_ms
    if post_window_ms is not None:
        config.feedback_response_windows_ms = (post_window_ms,)
    if smooth_trials is not None:
        setattr(config, "smooth_trials", smooth_trials)
    files = find_subject_exports(Path(derivatives_dir), subject)
    output_dir = Path(output_dir) if output_dir is not None else config.resolved_output_dir(files.subject_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    trial_df = normalize_trial_table(pd.read_csv(files.trial_csv), files.subject)
    selected, block_qc = select_feedback_trials(trial_df, config)
    pupil_df = pd.read_csv(files.pupil_csv)
    blink_events = load_optional_csv(files.blink_events_csv)
    recording_segments = load_optional_csv(files.recording_segments_csv)
    messages = load_optional_csv(files.messages_csv)
    samples_preprocessed = preprocess_pupil_samples(pupil_df, trial_df, blink_events, recording_segments, config)
    pupil_metrics, blink_metrics, trial_qc = compute_trial_metrics(selected, samples_preprocessed, blink_events, config)
    median_rt = pupil_metrics["decision_dynamic_rt_ms"].median()
    if np.isfinite(median_rt) and median_rt > 0:
        pupil_metrics["decision_fixed_window_ms"] = median_rt
        pupil_metrics["decision_fixed_corrected_mean"] = pupil_metrics["decision_dynamic_corrected_mean"]
    else:
        pupil_metrics["decision_fixed_window_ms"] = np.nan
        pupil_metrics["decision_fixed_corrected_mean"] = np.nan
    drift_qc = compute_trial_drift_qc(samples_preprocessed, selected, config)
    if not drift_qc.empty:
        drift_qc = drift_qc.merge(selected[["global_trial_id", "trial_index_across_rounds"]], on="global_trial_id", how="left")
    block_drift = summarize_block_drift(drift_qc)
    calibration_qc = parse_calibration_validation_messages(messages, files.subject, output_dir) if messages is not None else pd.DataFrame()
    gaze_confound = gaze_pupil_confound_qc(pupil_metrics)
    summary = summarize_rounds(pupil_metrics, blink_metrics)
    round2 = pupil_metrics[pupil_metrics["feedback_round"] == 2]
    change_rows = []
    if not round2.empty:
        for col, _ in metric_columns():
            try:
                change_rows.append(asdict(best_change_point(round2, col, config)))
            except ValueError as exc:
                change_rows.append({"metric": col, "split_trial": np.nan, "split_global_trial_id": np.nan, "improvement_ratio": np.nan, "single_sse": np.nan, "piecewise_sse": np.nan, "left_slope": np.nan, "right_slope": np.nan, "left_mean": np.nan, "right_mean": np.nan, "bootstrap_stability": np.nan, "exploratory_candidate": True, "qc_warning": str(exc)})
    change_points = pd.DataFrame(change_rows)
    prefix = files.subject
    samples_csv = output_dir / f"{prefix}_pupil_samples_preprocessed.csv"
    pupil_csv = output_dir / f"{prefix}_trial_pupil_metrics.csv"
    blink_csv = output_dir / f"{prefix}_trial_blink_metrics.csv"
    qc_csv = output_dir / f"{prefix}_trial_qc.csv"
    drift_csv = output_dir / f"{prefix}_trial_drift_qc.csv"
    block_drift_csv = output_dir / f"{prefix}_block_drift_qc.csv"
    calibration_csv = output_dir / f"{prefix}_calibration_validation_qc.csv"
    block_qc_csv = output_dir / f"{prefix}_feedback_block_trial_count_qc.csv"
    gaze_confound_csv = output_dir / f"{prefix}_gaze_pupil_confound_qc.csv"
    summary_csv = output_dir / f"{prefix}_window_metrics_round_summary.csv"
    change_csv = output_dir / f"{prefix}_round2_change_point_candidates.csv"
    windows_csv = output_dir / f"{prefix}_window_definitions.csv"
    manifest_json = output_dir / f"{prefix}_analysis_manifest.json"
    samples_preprocessed.to_csv(samples_csv, index=False, encoding="utf-8-sig")
    pupil_metrics.to_csv(pupil_csv, index=False, encoding="utf-8-sig")
    blink_metrics.to_csv(blink_csv, index=False, encoding="utf-8-sig")
    trial_qc.to_csv(qc_csv, index=False, encoding="utf-8-sig")
    drift_qc.to_csv(drift_csv, index=False, encoding="utf-8-sig")
    block_drift.to_csv(block_drift_csv, index=False, encoding="utf-8-sig")
    calibration_qc.to_csv(calibration_csv, index=False, encoding="utf-8-sig")
    block_qc.to_csv(block_qc_csv, index=False, encoding="utf-8-sig")
    gaze_confound.to_csv(gaze_confound_csv, index=False, encoding="utf-8-sig")
    summary.to_csv(summary_csv, index=False, encoding="utf-8-sig")
    change_points.to_csv(change_csv, index=False, encoding="utf-8-sig")
    window_definitions(config).to_csv(windows_csv, index=False, encoding="utf-8-sig")
    figures = plot_qc_figures(files.subject, output_dir, samples_preprocessed, pupil_metrics, blink_metrics, trial_qc, drift_qc, config)
    write_manifest(manifest_json, files.subject, files, config, {"recorded_eye": first_value(pupil_df, "recorded_eye"), "block_qc": block_qc.to_dict(orient="records")})
    return AnalysisResult(files.subject, output_dir, pupil_csv, summary_csv, change_csv, windows_csv, figures, pupil_metrics, summary, change_points)


def analyze_all_subjects(derivatives_dir: Path, subjects: list[str] | None = None, output_folder_name: str | None = None, only_missing_analysis: bool = False, config: PipelineConfig | None = None, **kwargs) -> list[AnalysisResult]:
    derivatives_dir = Path(derivatives_dir)
    config = config or PipelineConfig(derivatives_dir=derivatives_dir)
    if output_folder_name is not None:
        config.output_folder_name = output_folder_name
    for key, value in kwargs.items():
        if hasattr(config, key):
            setattr(config, key, value)
        elif key == "first_n_trials":
            config.expected_feedback_trials_per_block = int(value)
    subjects = subjects or discover_subjects(derivatives_dir)
    results: list[AnalysisResult] = []
    failures: list[dict[str, object]] = []
    for subject in subjects:
        subject_dir = derivatives_dir / subject
        if only_missing_analysis and has_completed_window_analysis(subject_dir, subject, config.output_folder_name, config.expected_feedback_trials_per_block):
            print(f"[skip] {subject}: existing window analysis found")
            continue
        try:
            results.append(analyze_subject_windows(derivatives_dir, subject, config=config))
        except Exception as exc:
            failures.append({"subject": subject, "stage": "python_analysis", "exception_type": type(exc).__name__, "exception_message": str(exc), "traceback": traceback.format_exc(), "timestamp": datetime.now().isoformat(timespec="seconds")})
            print(f"[failed] {subject}: {exc}")
    if failures:
        pd.DataFrame(failures).to_csv(derivatives_dir / "pipeline_failures.csv", index=False, encoding="utf-8-sig")
    return results


def first_value(df: pd.DataFrame, col: str) -> object:
    return df[col].dropna().iloc[0] if col in df.columns and df[col].notna().any() else None


