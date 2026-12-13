"""QC and first-pass feature extraction for experiment mouse trajectories."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd


SAMPLE_COLUMNS = {
    "global_trial_id", "block_index", "trial_in_block", "sample_index",
    "sample_time_getsecs", "time_from_choice_onset_sec", "x_px", "y_px",
    "left_button", "middle_button", "right_button",
}

TRIAL_COLUMNS = {
    "global_trial_id", "block_index", "trial_in_block", "choice_onset_getsecs",
    "response_time_sec", "choice", "n_samples", "recording_complete",
    "screen_width_px", "screen_height_px", "bet_button_x1", "bet_button_y1",
    "bet_button_x2", "bet_button_y2", "nobet_button_x1", "nobet_button_y1",
    "nobet_button_x2", "nobet_button_y2",
}

KEYS = ["global_trial_id", "block_index", "trial_in_block"]


def require_columns(frame: pd.DataFrame, required: set[str], label: str) -> None:
    missing = sorted(required.difference(frame.columns))
    if missing:
        raise ValueError(f"{label} missing required columns: {missing}")


def count_direction_reversals(values: np.ndarray, tolerance_px: float = 1.0) -> int:
    delta = np.diff(values.astype(float))
    signs = np.sign(delta[np.abs(delta) > tolerance_px])
    if signs.size < 2:
        return 0
    return int(np.sum(signs[1:] != signs[:-1]))


def target_contains(row: pd.Series, x: float, y: float) -> bool:
    if int(row["choice"]) == 1:
        bounds = (row["bet_button_x1"], row["bet_button_y1"],
                  row["bet_button_x2"], row["bet_button_y2"])
    else:
        bounds = (row["nobet_button_x1"], row["nobet_button_y1"],
                  row["nobet_button_x2"], row["nobet_button_y2"])
    x1, y1, x2, y2 = map(float, bounds)
    return x1 <= x <= x2 and y1 <= y <= y2


def extract_one(group: pd.DataFrame, trial: pd.Series) -> dict[str, object]:
    group = group.sort_values("sample_index", kind="stable")
    x = group["x_px"].to_numpy(float)
    y = group["y_px"].to_numpy(float)
    t_abs = group["sample_time_getsecs"].to_numpy(float)
    t_rel = group["time_from_choice_onset_sec"].to_numpy(float)
    dt = np.diff(t_abs)

    dx = np.diff(x)
    dy = np.diff(y)
    steps = np.hypot(dx, dy)
    path_length = float(np.sum(steps))
    displacement = float(np.hypot(x[-1] - x[0], y[-1] - y[0]))

    line_dx = x[-1] - x[0]
    line_dy = y[-1] - y[0]
    denominator = float(np.hypot(line_dx, line_dy))
    if denominator > 0:
        perpendicular = np.abs(
            line_dy * x - line_dx * y + x[-1] * y[0] - y[-1] * x[0]
        ) / denominator
    else:
        perpendicular = np.zeros_like(x)

    duration = float(t_rel[-1] - t_rel[0]) if len(t_rel) > 1 else 0.0
    if len(t_rel) > 1 and duration > 0:
        normalized_time = (t_rel - t_rel[0]) / duration
        if hasattr(np, "trapezoid"):
            auc_abs_deviation = float(np.trapezoid(perpendicular, normalized_time))
        else:
            auc_abs_deviation = float(np.trapz(perpendicular, normalized_time))
    else:
        auc_abs_deviation = 0.0

    distance_from_start = np.hypot(x - x[0], y - y[0])
    moved = np.flatnonzero(distance_from_start >= 5.0)
    movement_onset = float(t_rel[moved[0]]) if moved.size else np.nan

    width = float(trial["screen_width_px"])
    height = float(trial["screen_height_px"])
    x_norm = x / width if width > 0 else np.full_like(x, np.nan)
    y_norm = y / height if height > 0 else np.full_like(y, np.nan)
    # 投币在左侧：镜像后所有最终选择目标统一在右侧。
    x_chosen_right = 1.0 - x_norm if int(trial["choice"]) == 1 else x_norm

    response_time = float(trial["response_time_sec"])
    rt_endpoint_error = abs(float(t_rel[-1]) - response_time)
    monotonic = bool(np.all(dt > 0)) if len(dt) else True
    final_in_target = target_contains(trial, float(x[-1]), float(y[-1]))
    count_matches = int(trial["n_samples"]) == len(group)
    complete = bool(trial["recording_complete"])

    result: dict[str, object] = {key: trial[key] for key in KEYS}
    result.update({
        "choice": int(trial["choice"]),
        "response_time_sec": response_time,
        "n_samples_actual": int(len(group)),
        "n_samples_reported": int(trial["n_samples"]),
        "median_sample_interval_ms": float(np.median(dt) * 1000) if len(dt) else np.nan,
        "largest_sample_interval_ms": float(np.max(dt) * 1000) if len(dt) else np.nan,
        "effective_sample_rate_hz": float(1.0 / np.median(dt)) if len(dt) and np.median(dt) > 0 else np.nan,
        "movement_onset_sec": movement_onset,
        "path_length_px": path_length,
        "displacement_px": displacement,
        "excess_path_length_px": path_length - displacement,
        "max_abs_deviation_px": float(np.max(perpendicular)),
        "auc_abs_deviation_px": auc_abs_deviation,
        "x_reversals": count_direction_reversals(x),
        "y_reversals": count_direction_reversals(y),
        "start_x_norm": float(x_norm[0]),
        "start_y_norm": float(y_norm[0]),
        "end_x_chosen_right_norm": float(x_chosen_right[-1]),
        "rt_endpoint_error_sec": rt_endpoint_error,
        "qc_time_strictly_increasing": monotonic,
        "qc_sample_count_matches": count_matches,
        "qc_final_point_in_chosen_target": final_in_target,
        "qc_recording_complete": complete,
    })
    result["qc_primary_valid"] = bool(
        monotonic and count_matches and final_in_target and complete and len(group) >= 2
    )
    return result


def run(samples_csv: Path, trials_csv: Path, output_dir: Path) -> pd.DataFrame:
    samples = pd.read_csv(samples_csv)
    trials = pd.read_csv(trials_csv)
    require_columns(samples, SAMPLE_COLUMNS, "mouse samples")
    require_columns(trials, TRIAL_COLUMNS, "mouse trials")

    if trials.duplicated(KEYS).any():
        duplicates = trials.loc[trials.duplicated(KEYS, keep=False), KEYS]
        raise ValueError(f"duplicate trial metadata keys found:\n{duplicates.to_string(index=False)}")

    trial_lookup = trials.set_index(KEYS, drop=False)
    rows: list[dict[str, object]] = []
    for key, group in samples.groupby(KEYS, sort=True, dropna=False):
        if key not in trial_lookup.index:
            raise ValueError(f"samples have no matching trial metadata: {key}")
        rows.append(extract_one(group, trial_lookup.loc[key]))

    features = pd.DataFrame(rows).sort_values(KEYS).reset_index(drop=True)
    output_dir.mkdir(parents=True, exist_ok=True)
    features.to_csv(output_dir / "mouse_trial_features_qc.csv", index=False)

    summary = {
        "samples_file": str(samples_csv),
        "trials_file": str(trials_csv),
        "n_sample_rows": int(len(samples)),
        "n_trial_metadata_rows": int(len(trials)),
        "n_trials_with_samples": int(len(features)),
        "n_primary_valid": int(features["qc_primary_valid"].sum()) if len(features) else 0,
        "primary_valid_ratio": float(features["qc_primary_valid"].mean()) if len(features) else None,
        "median_effective_sample_rate_hz": (
            float(features["effective_sample_rate_hz"].median()) if len(features) else None
        ),
    }
    (output_dir / "mouse_qc_summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    return features


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples_csv", type=Path)
    parser.add_argument("trials_csv", type=Path)
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    features = run(args.samples_csv, args.trials_csv, args.output_dir)
    print(f"Wrote QC/features for {len(features)} trials to {args.output_dir}")


if __name__ == "__main__":
    main()
