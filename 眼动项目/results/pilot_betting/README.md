# 预实验投注率轨迹核验（2026-12-16）

本核验采用 `data_valid_manifest.csv` 中 `include_primary` 的 4 人及 `include_caution` 的 3 人，共 7 人。各人的两轮反馈行为均有完整的 60 次选择。实验代码将 `choice=1` 定义为“投注”；第二轮先验提示对应 30%，实际结果概率由程序设为 60%。第一轮实际结果概率为 70%。

直接读取这 7 人的原始行为 MAT，并与旧 `full_analysis_behavior_trials_60.csv` 逐试次核对：**第二轮 420/420 个选择一致**。旧 CSV 包含 14 人，不能整体当作当前 QC 有效样本。原始 QC 表中的编号及路径没有进入公开结果。

|指标|第一轮|第二轮|
|---|---:|---:|
|第 1–20 次投注率|0.857|0.450|
|第 41–60 次投注率|0.850|0.471|
|末段减初段（被试平均）|−0.007|+0.021|
|第二轮每 10 次投注率|—|0.357, 0.543, 0.471, 0.600, 0.600, 0.343|

第二轮 7 人中 4 人末段高于初段，3 人低于初段。被试层面末段减初段均值为 **+0.021**，被试重抽样 95% 区间为 **[−0.171, +0.186]**，双侧精确符号翻转检验 **p=0.891**。严格 `include_primary` 的 4 人平均变化为 **+0.150**，另 3 名 `include_caution` 被试为 **−0.150**。因此当前样本没有稳定支持第二轮投注率随试次上升；末 10 次的组均值还回落到 0.343。小样本与质量分组差异使估计很不确定。

第一轮整体投注率比第二轮高约 0.383，但两轮结果概率不同，不能从该差异推断学习率交叉反转。投注率是可观测选择行为，也不是学习率本身。若要检验反转机制，还需先定义先验一致与不一致证据、检验模型拟合与跨轮可比性，并预先确定对照与纳入标准。

公开附件为 [组级 10 次窗口数据](../../data/summary/bet_trajectory_aggregate.csv)、[图](bet_trajectory.png)及[数值摘要](bet_trajectory_summary.json)。图仅显示组均值，未公开个人轨迹。复算脚本为 [behavior_bet_trajectory.py](../../analysis/behavior_bet_trajectory.py)，需由有数据访问权限者指定本地 MAT、QC 清单与旧行为 CSV 路径；原始 EDF/MAT 和逐人记录未发布。

第二轮单独的[逐试次时序图](round2_betting_timeseries.png)同时给出每次试验的组投注率和居中 9 次移动平均；对应的[逐试次组级数据](../../data/summary/round2_betting_per_trial.csv)可直接复绘。移动平均只用于显示走势，不是模型拟合或显著性检验。

```text
python analysis/behavior_bet_trajectory.py --behavior-dir <行为MAT目录> --qc-manifest <QC清单CSV> --published-trials <旧行为逐试次CSV> --output-dir results/pilot_betting --aggregate-dir data/summary
```

上述区间为固定种子下 20,000 次被试重抽样的百分位区间；p 值枚举 2^7 种被试内前后差值符号翻转。它们用于探索性不确定性评估，未进行功效充分的确证性检验。
