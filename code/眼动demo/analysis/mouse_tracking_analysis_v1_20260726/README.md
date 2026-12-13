# 鼠标轨迹分析框架 v1

本目录对应 `眼动实验程序_mouse_tracking_v1_20260726` 的 CSV 输出。

## 第一阶段：QC 与基础特征

```powershell
python mouse_tracking_qc_features.py `<subject>_mouse_samples.csv` `<subject>_mouse_trials.csv` --output-dir output
```

输出：

- `mouse_trial_features_qc.csv`：逐 trial QC、采样率和基础轨迹特征。
- `mouse_qc_summary.json`：文件级有效率和采样概况。

主要有效标准要求时间严格递增、样本数一致、最后坐标进入所选按钮、未被校准中断且至少有两个采样点。不要根据结果反复修改 QC 阈值；正式分析前固定阈值并记录版本。

## 第二阶段：trial-level 混合模型

将特征表与行为/计算模型 trial 表按 `global_trial_id` 合并。优先结局为：

- `max_abs_deviation_px`
- `auc_abs_deviation_px`
- `excess_path_length_px`
- `movement_onset_sec`
- `x_reversals`

主要预测变量为价值差、预测误差、不确定性、动态学习率或变化点概率。模型至少控制反应时、block、trial 序号、最终选择和上一 trial 结果，并设置被试随机截距；数据量允许时加入关键预测变量的随机斜率。连续预测变量在被试内中心化，并报告估计值、95% CI、效应量和模型诊断。

## 第三阶段：完整轨迹

对坐标按屏幕尺寸归一化，把投币（左侧）轨迹水平镜像，使最终所选目标统一到右侧，再把每条轨迹重采样为 101 个时间点。使用 GAMM 或时间分辨混合模型检验价值差/不确定性对轨迹偏移的时间进程，并对多重比较或平滑项复杂度进行控制。

## 第四阶段：汇聚证据

鼠标轨迹不能单独证明信念结构变化。最终结论应比较选择、反应时、鼠标、注视和瞳孔是否共同在模型推断的高不确定性或信念变化点附近发生一致变化，并报告 primary-only、全部有效 trial 和严格 QC 三套敏感性分析。
