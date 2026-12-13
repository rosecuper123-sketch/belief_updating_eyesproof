from pathlib import Path

from eyelink_pipeline import PipelineConfig, run_full_pipeline

config = PipelineConfig(
    derivatives_dir=Path(r"D:\2026project\dynamic lr in belief updating\眼动demo\analysis\derivatives"),
    first_n_trials=60,
    pre_window_ms=(-500, 0),
    post_window_ms=(0, 500),
    smooth_trials=9,
)

results = run_full_pipeline(config=config, subjects=["S01"], run_conversion=False)
result = results[0]

print("Subject:", result.subject)
print("Output:", result.output_dir)
print("Metrics CSV:", result.metrics_csv)
print("Figures:")
for path in result.figure_paths:
    print(" -", path)
print("\nRound summary:")
print(result.summary.to_string(index=False))
