from __future__ import annotations

import shutil
import sys
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from eyelink_pipeline.config import PipelineConfig
from eyelink_pipeline.pupil_preprocessing import preprocess_pupil_samples, window_mean
from eyelink_pipeline.window_analysis import analyze_subject_windows, normalize_trial_table, select_feedback_trials


def build_trial_rows() -> list[dict[str, object]]:
    rows = []
    seq = 1
    for block, phase, n in [(1, "no_feedback", 20), (2, "feedback", 60), (3, "no_feedback", 20), (4, "feedback", 60)]:
        for trial in range(1, n + 1):
            start = seq * 10000
            rows.append(
                dict(
                    source_file="T01.edf",
                    trial_id=seq,
                    trial_sequence=seq,
                    global_trial_id=seq,
                    block_phase=phase,
                    block_index=block,
                    trial_in_block=trial,
                    trial_start_time=start,
                    trial_end_time=start + 3300,
                    stimulus_onset_time=start + 600,
                    response_made_time=start + 1100,
                    feedback_onset_time=start + 1600,
                    iti_onset_time=start + 3300,
                    fix_onset_time=start + 100,
                )
            )
            seq += 1
    return rows


def test_feedback_trial_counts() -> None:
    cfg = PipelineConfig()
    trials = normalize_trial_table(pd.DataFrame(build_trial_rows()), "T01")
    selected, qc = select_feedback_trials(trials, cfg)
    assert len(selected) == 120
    assert qc["qc_block_trial_count_ok"].all()
    bad = [r for r in build_trial_rows() if not (r["block_index"] == 2 and r["trial_in_block"] == 60)]
    try:
        select_feedback_trials(normalize_trial_table(pd.DataFrame(bad), "T01"), cfg)
    except ValueError as exc:
        assert "trial_count=59" in str(exc)
    else:
        raise AssertionError("59-trial feedback block did not fail in strict mode")


def test_blink_loss_padding_interpolation_and_window_qc() -> None:
    cfg = PipelineConfig(lowpass_cutoff_hz=None, max_interpolation_gap_ms=50, long_tracking_loss_ms=80)
    times = np.arange(0, 1000, 10, dtype=float)
    pupil = np.full_like(times, 1000.0)
    pupil[(times >= 200) & (times <= 230)] = 0
    pupil[(times >= 600) & (times <= 800)] = 0
    samples = pd.DataFrame(dict(time=times, pupil_size_raw=pupil, gaze_x=960.0, gaze_y=540.0, is_zero_artifact=pupil == 0))
    trials = pd.DataFrame([dict(trial_start_time=0, trial_end_time=990, global_trial_id=1)])
    blink = pd.DataFrame([dict(blink_start_time=205, blink_end_time=225)])
    segments = pd.DataFrame([dict(segment_id=1, start_time=0, end_time=990)])
    pre = preprocess_pupil_samples(samples, trials, blink, segments, cfg)
    assert pre["is_true_blink"].sum() >= 1
    assert pre["is_blink_padded"].sum() > pre["is_true_blink"].sum()
    assert pre["is_tracking_loss"].sum() >= 20
    assert pre.loc[(pre.time >= 600) & (pre.time <= 800), "is_interpolated"].sum() == 0
    stat = window_mean(pre, 600, 800, 0, 990, 0.8, cfg, 1)
    assert stat.excluded and np.isnan(stat.value)


def test_full_synthetic_subject(tmp_root: Path) -> None:
    cfg = PipelineConfig(derivatives_dir=tmp_root, lowpass_cutoff_hz=None, change_point_bootstrap_iterations=5, screen_center_x=960, screen_center_y=540)
    subject_dir = tmp_root / "T01"
    subject_dir.mkdir(parents=True)
    rows = [r for r in build_trial_rows() if r["block_phase"] == "feedback"]
    samples = []
    for row in rows:
        for tm in range(int(row["trial_start_time"]), int(row["trial_end_time"]) + 1, 10):
            value = 1000 + row["trial_in_block"] * 0.2 + (50 if row["feedback_onset_time"] + 500 <= tm < row["feedback_onset_time"] + 1500 else 0)
            samples.append(dict(source_file="T01.edf", time=tm, recorded_eye="left", pupil_size_raw=value, pupil_size_clean=value, gaze_x=960, gaze_y=540, is_zero_artifact=0, is_extreme_artifact=0))
    pd.DataFrame(rows).to_csv(subject_dir / "T01_trial_summary.csv", index=False)
    pd.DataFrame(samples).to_csv(subject_dir / "T01_pupil_samples.csv", index=False)
    pd.DataFrame([dict(source_file="T01.edf", recorded_eye="left", event_eye="left", blink_start_time=rows[10]["trial_start_time"] + 1200, blink_end_time=rows[10]["trial_start_time"] + 1300, blink_duration_ms=100)]).to_csv(subject_dir / "T01_blink_events.csv", index=False)
    pd.DataFrame([dict(segment_id=1, start_time=min(s["time"] for s in samples), end_time=max(s["time"] for s in samples), n_samples=len(samples), duration_ms=max(s["time"] for s in samples)-min(s["time"] for s in samples), median_dt_ms=10, largest_gap_ms=6700)]).to_csv(subject_dir / "T01_recording_segments.csv", index=False)
    pd.DataFrame([dict(source_file="T01.edf", conversion_status="success", recorded_eye="left")]).to_csv(subject_dir / "T01_file_summary.csv", index=False)
    result = analyze_subject_windows(tmp_root, "T01", config=cfg)
    assert len(result.metrics) == 120
    assert (result.output_dir / "T01_trial_blink_metrics.csv").exists()
    assert (result.output_dir / "T01_analysis_manifest.json").exists()


def main() -> None:
    tmp_root = Path(__file__).resolve().parent / "_synthetic_derivatives"
    if tmp_root.exists():
        shutil.rmtree(tmp_root)
    test_feedback_trial_counts()
    test_blink_loss_padding_interpolation_and_window_qc()
    test_full_synthetic_subject(tmp_root)
    print("All minimal pipeline validation tests passed.")


if __name__ == "__main__":
    main()
