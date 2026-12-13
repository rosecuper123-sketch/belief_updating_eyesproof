from __future__ import annotations

from pathlib import Path

from .config import PipelineConfig
from .matlab_bridge import run_matlab_conversion
from .window_analysis import AnalysisResult, analyze_all_subjects, analyze_subject_windows, discover_subjects_from_data


def run_full_pipeline(
    config: PipelineConfig | None = None,
    subjects: list[str] | None = None,
    run_conversion: bool = True,
    matlab_timeout_sec: int | None = None,
    subjects_from_data: bool = False,
    only_missing_analysis: bool = False,
    force_reprocess: bool = False,
) -> list[AnalysisResult]:
    """Run MATLAB conversion followed by Python preprocessing/QC/window analysis.

    By default Python re-analyzes all selected subjects every time. The
    `only_missing_analysis` flag is retained only for backward compatibility.
    """
    config = config or PipelineConfig()
    if subjects_from_data:
        subjects = discover_subjects_from_data(config.data_dir)
    if run_conversion:
        run_matlab_conversion(
            data_dir=config.data_dir,
            edfmex_dir=config.edfmex_dir,
            output_dir=config.derivatives_dir,
            workflow_dir=config.matlab_workflow_dir,
            matlab_executable=config.matlab_executable,
            conversion_script=config.conversion_script,
            timeout_sec=matlab_timeout_sec,
            force_reprocess=force_reprocess,
        )
    return analyze_all_subjects(
        derivatives_dir=config.derivatives_dir,
        subjects=subjects,
        config=config,
        only_missing_analysis=only_missing_analysis,
    )


def run_subject_analysis(
    derivatives_dir: Path,
    subject: str,
    output_dir: Path | None = None,
    config: PipelineConfig | None = None,
) -> AnalysisResult:
    config = config or PipelineConfig(derivatives_dir=Path(derivatives_dir))
    return analyze_subject_windows(
        derivatives_dir=Path(derivatives_dir),
        subject=subject,
        output_dir=output_dir,
        config=config,
    )
