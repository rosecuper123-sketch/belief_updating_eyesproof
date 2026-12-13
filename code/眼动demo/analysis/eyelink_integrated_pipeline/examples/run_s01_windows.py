from pathlib import Path

from eyelink_pipeline import PipelineConfig, run_full_pipeline

config = PipelineConfig(
    derivatives_dir=Path(r"D:\2026project\dynamic lr in belief updating\眼动demo\analysis\derivatives"),
    first_n_trials=60,
    pre_window_ms=(-500, 0),
    post_window_ms=(0, 500),
    smooth_trials=9,
)

# S01 already has converted CSV exports, so this example skips MATLAB conversion.
results = run_full_pipeline(config=config, subjects=["S01"], run_conversion=False)
print(results[0].summary)
print(results[0].output_dir)
