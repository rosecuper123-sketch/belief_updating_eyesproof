from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path


ALIGNMENT_ROOT = Path(r"D:\2026project\dynamic lr in belief updating\眼动demo\analysis\alignment")
BEHAV_DATA_DIR = ALIGNMENT_ROOT.parent / "data_behav"
EYE_DATA_DIR = ALIGNMENT_ROOT.parent / "data_eye"
DERIVATIVES_DIR = ALIGNMENT_ROOT.parent / "derivatives"
DATA_VALID_DIR = ALIGNMENT_ROOT.parent / "data_valid"
MODEL_FITTING_DIR = ALIGNMENT_ROOT.parent / "model_fitting"
MANIFEST_FILE = DATA_VALID_DIR / "data_valid_manifest.csv"


@dataclass(slots=True)
class AlignmentConfig:
    subject: str = ""

    baseline_anchor: str = "fix_onset_time"
    baseline_window_ms: tuple[int, int] = (0, 1000)

    decision_anchor: str = "stimulus_onset_time"
    decision_dynamic: bool = True
    decision_fixed_window_ms: int | None = None

    feedback_anchor: str = "feedback_onset_time"
    feedback_window_ms: tuple[int, int] = (0, 2000)

    min_baseline_valid_ratio: float = 0.50
    min_decision_valid_ratio: float = 0.50
    min_feedback_valid_ratio: float = 0.50
    min_trial_valid_ratio: float = 0.80
    max_interpolated_ratio: float = 0.30

    blink_padding_before_ms: int = 50
    blink_padding_after_ms: int = 50
    max_interpolation_gap_ms: int = 300
    lowpass_cutoff_hz: float | None = 4.0
    pupil_mad_multiplier: float = 6.0
    pupil_velocity_threshold: float = 75.0
    long_tracking_loss_ms: int = 500
    pupil_zero_is_invalid: bool = True

    def __post_init__(self):
        if self.subject:
            subject_clean = self.subject.replace(" ", "_")
            if self.decision_fixed_window_ms is None and self.decision_dynamic:
                self.decision_fixed_window_ms = None

    @property
    def aligned_dir(self) -> Path:
        return ALIGNMENT_ROOT / "aligned"

    @property
    def derived_dir(self) -> Path:
        return ALIGNMENT_ROOT / "derived"

    def window_label(self) -> str:
        parts = [
            f"baseline_{self.baseline_window_ms[0]}_{self.baseline_window_ms[1]}",
        ]
        if self.decision_dynamic:
            parts.append("decision_dynamic")
        elif self.decision_fixed_window_ms is not None:
            parts.append(f"decision_fixed_{self.decision_fixed_window_ms}ms")
        parts.append(f"feedback_{self.feedback_window_ms[0]}_{self.feedback_window_ms[1]}")
        return "_".join(parts)
