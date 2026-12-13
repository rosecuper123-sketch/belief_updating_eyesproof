# EyeLink Integrated Pipeline

这个文件夹把两段流程整合到一个 Python 可调用入口中：

1. EDF 初始数据转换：通过 MATLAB `run_eyelink_workflow_v5.m` 调用 Edf2Mat/edfmex，将 EDF 转为 MAT、CSV 与 QC 表。
2. 窗口时序分析：用 Python 读取 `*_trial_summary.csv` 和 `*_pupil_samples.csv`，输出 feedback block 中逐 trial 的瞳孔和眨眼时序指标。

## 默认路径

默认配置位于 `eyelink_pipeline/config.py`：

- EDF 原始数据：`D:\2026project\dynamic lr in belief updating\眼动demo\analysis\data`
- derivatives 输出：`D:\2026project\dynamic lr in belief updating\眼动demo\analysis\derivatives`
- MATLAB 工作流：`D:\2026project\dynamic lr in belief updating\眼动demo\analysis\eyelink_workflow`
- edfmex：`D:\2026project\dynamic lr in belief updating\眼动demo\edfmex`

## 直接运行已有转换结果

如果 `derivatives/S01` 中已经存在：

- `S01_trial_summary.csv`
- `S01_pupil_samples.csv`

可以直接运行窗口分析：

```powershell
cd "D:\2026project\dynamic lr in belief updating\眼动demo\analysis\eyelink_integrated_pipeline"
python run_pipeline.py --skip-conversion --subject S01
```

如果系统没有 `python` 命令，可在 VSCode 中选择 Python 解释器后点击运行，或使用完整 Python 路径运行。

## 从 Python 函数调用

```python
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

print(result.summary)
print(result.metrics_csv)
print(result.figure_paths)
```

## 从 EDF 开始完整运行

需要 MATLAB、Edf2Mat 和 edfmex 可用：

```powershell
python run_pipeline.py --subject S01
```

这会先调用 MATLAB 的 `run_eyelink_workflow_v5.m` 转换 `analysis/data` 里的 EDF，再运行 Python 窗口分析。

如果 MATLAB 可执行文件不叫 `matlab`，指定完整路径：

```powershell
python run_pipeline.py --subject S01 --matlab "C:\Program Files\MATLAB\R2024b\bin\matlab.exe"
```


## 增量运行：只处理新数据

持续收被试时，推荐使用增量流程，避免旧 EDF 每次都重新转换。

### MATLAB：只转换新增 EDF

在 MATLAB 中运行：

```matlab
cd('D:\2026project\dynamic lr in belief updating\眼动demo\analysis\eyelink_workflow')

results = run_eyelink_workflow_incremental( ...
    'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\data', ...
    'D:\2026project\dynamic lr in belief updating\眼动demo\edfmex', ...
    'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\derivatives');
```

判定一个 EDF 是否已完成转换的条件是：`derivatives/<subject>/` 下已有 `*_trial_summary.csv`、`*_pupil_samples.csv`、`*_file_summary.csv`，且 `conversion_status` 为 `success`。

若确实需要强制重转所有 EDF：

```matlab
results = run_eyelink_workflow_incremental(dataDir, edfmexDir, outputDir, true);
```

### Python：只分析未生成窗口结果的 subject

MATLAB 转换完成后，在 VSCode 终端运行：

```powershell
python run_pipeline.py --skip-conversion --subjects-from-data --only-missing-analysis
```

含义：

- `--skip-conversion`：Python 不再启动 MATLAB。
- `--subjects-from-data`：只检查 `data/*.edf` 对应的 subject，不混入旧 derivatives。
- `--only-missing-analysis`：如果某个 subject 已有完整 `window_timecourse_analysis` 输出，就跳过。

如果只分析一个新被试，例如 `S22`：

```powershell
python run_pipeline.py --skip-conversion --subject S22 --only-missing-analysis
```
## 当前窗口定义

- `baseline_1000ms_mean_pupil`：注视点呈现的 1 s 基线（刺激前 `-1000` 到 `0 ms`），锚点为 `stimulus_onset_time`，对齐 `FIX_ONSET` 后 1 s 十字注视点。
- `decision_dynamic_raw_mean`：选项呈现到被试按键的动态窗口（`STIMULUS_ONSET [0, RT_ms)`），锚点为 `stimulus_onset_time`。
- `decision_dynamic_corrected_mean`：决策动态窗口减去基线校正。
- `feedback_0_500_raw_mean` / `feedback_0_2000_raw_mean`：反馈刺激呈现后 `0-500 ms` / `0-2000 ms` 瞳孔均值，锚点为 `feedback_onset_time`。
- `feedback_0_500_corrected_mean` / `feedback_0_2000_corrected_mean`：反馈窗口减去反馈基线（`FEEDBACK_ONSET [-500, 0)`）校正值。
- `post_result_500ms_mean_pupil`（遗留）：反馈后 0-500 ms 瞳孔均值。
- `delta_result_minus_baseline`（遗留）：结果后 500 ms 瞳孔均值减去基线 1000 ms 均值。

## 主要输出

单被试默认输出到：

`derivatives/<subject>/window_timecourse_analysis/`

包括：

- `<subject>_feedback60_window_metrics_by_trial.csv`：逐 trial 指标表。
- `<subject>_feedback60_window_metrics_round_summary.csv`：两轮 feedback 汇总。
- `<subject>_feedback60_round2_change_point_candidates.csv`：第二轮 feedback 候选转折点。
- `<subject>_feedback60_window_definitions.csv`：分析窗口定义。
- `<subject>_feedback60_window_metric_sequences.png`：两轮 feedback 分 block 的平滑时序图。
- `<subject>_feedback60_window_metrics_across_rounds.png`：跨两轮连续 120 trial 时序图。
- `<subject>_feedback60_round2_change_diagnostics.png`：第二轮候选规则切换/状态转折诊断图。

## 解释边界

这个流程只负责从眼动数据生成时序指标。若要把眨眼率解释为 prediction error、规则切换或学习率变化，需要继续并入行为数据，例如 choice、reward、switch/stay、signed PE、unsigned PE 或模型估计的 trial-wise learning signal。

