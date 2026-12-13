from __future__ import annotations

from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any
import hashlib
import json


DEFAULT_ANALYSIS_ROOT = Path(r"D:\2026project\dynamic lr in belief updating\眼动demo\analysis")
DEFAULT_DATA_DIR = DEFAULT_ANALYSIS_ROOT / "data_eye"
DEFAULT_DERIVATIVES_DIR = DEFAULT_ANALYSIS_ROOT / "derivatives"
DEFAULT_WORKFLOW_DIR = DEFAULT_ANALYSIS_ROOT / "edf2mat"
DEFAULT_EDFMEX_DIR = Path(r"D:\2026project\dynamic lr in belief updating\眼动demo\edfmex")


@dataclass(slots=True)
class PipelineConfig:
    """Central configuration for EDF conversion, pupil preprocessing, blink metrics and QC."""

    data_dir: Path = DEFAULT_DATA_DIR
    derivatives_dir: Path = DEFAULT_DERIVATIVES_DIR
    edfmex_dir: Path = DEFAULT_EDFMEX_DIR
    matlab_workflow_dir: Path = DEFAULT_WORKFLOW_DIR
    matlab_executable: str = "matlab"
    conversion_script: str = "run_eyelink_workflow_v5"
    incremental_conversion_script: str = "run_eyelink_workflow_incremental"
    output_folder_name: str = "window_timecourse_analysis_v2"
    smooth_trials: int = 9
    first_n_trials: int | None = None
    pre_window_ms: tuple[int, int] | None = None
    post_window_ms: tuple[int, int] | None = None

    expected_feedback_blocks: int = 2
    expected_feedback_trials_per_block: int = 60
    strict_feedback_trial_count: bool = True
    expected_no_feedback_trials_per_block: int | None = None

    pupil_zero_is_invalid: bool = True
    pupil_legacy_extreme_threshold: float = 5000.0
    use_legacy_extreme_threshold: bool = False
    pupil_outlier_method: str = "mad_and_velocity"
    pupil_mad_multiplier: float = 6.0
    pupil_velocity_threshold: float = 75.0
    blink_padding_before_ms: int = 50
    blink_padding_after_ms: int = 50
    max_interpolation_gap_ms: int = 300
    interpolation_method: str = "linear"
    lowpass_cutoff_hz: float | None = 4.0
    target_sample_rate_hz: float | None = None
    min_baseline_valid_ratio: float = 0.50
    min_response_valid_ratio: float = 0.50
    min_trial_valid_ratio: float = 0.80
    max_interpolated_ratio: float = 0.30
    long_tracking_loss_ms: int = 500

    stimulus_epoch_ms: tuple[int, int] = (-500, 2500)
    feedback_epoch_ms: tuple[int, int] = (-1000, 3000)
    stimulus_baseline_ms: tuple[int, int] = (-1000, 0)
    feedback_baseline_ms: tuple[int, int] = (-500, 0)
    feedback_response_windows_ms: tuple[tuple[int, int], ...] = ((0, 500), (0, 2000), (500, 1500), (1500, 2500))
    baseline_method: str = "subtract"

    screen_center_x: float | None = None
    screen_center_y: float | None = None
    screen_width_px: float | None = None
    screen_height_px: float | None = None
    monitor_width_cm: float | None = None
    viewing_distance_cm: float | None = None
    fixation_drift_window_ms: tuple[int, int] = (200, 800)
    min_drift_window_valid_ms: int = 200
    drift_warning_px: float = 120.0
    drift_exclusion_px: float | None = None
    drift_warning_deg: float | None = None
    drift_exclusion_deg: float | None = None
    rolling_drift_window_trials: int = 15

    min_segment_trials: int = 10
    change_point_bootstrap_iterations: int = 200
    random_seed: int = 20260722

    converter_version: str = "run_eyelink_workflow_v5_eye_events_segments_v2"
    python_analysis_version: str = "eyelink_integrated_pipeline_v2"

    def __post_init__(self) -> None:
        if self.first_n_trials is not None:
            self.expected_feedback_trials_per_block = int(self.first_n_trials)
        if self.pre_window_ms is not None:
            self.stimulus_baseline_ms = tuple(self.pre_window_ms)
        if self.post_window_ms is not None:
            self.feedback_response_windows_ms = (tuple(self.post_window_ms),)

    def resolved_output_dir(self, subject_dir: Path) -> Path:
        return subject_dir / self.output_folder_name

    def to_manifest_dict(self) -> dict[str, Any]:
        data = asdict(self)
        for key, value in list(data.items()):
            if isinstance(value, Path):
                data[key] = str(value)
        return data

    def config_hash(self) -> str:
        payload = json.dumps(self.to_manifest_dict(), ensure_ascii=False, sort_keys=True, default=str)
        return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:16]


