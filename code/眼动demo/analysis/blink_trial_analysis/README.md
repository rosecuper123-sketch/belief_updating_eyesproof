# blink_trial_analysis — 眨眼频率分析管线

眨眼频率（blink frequency）跨试次分析与 M3.1 隐变量联合分析。分两阶段：

1. **行为数据总览分析**（01–05）：描述性统计 + trial 级眨眼频率的试次趋势（Poisson/NB GLMM）+ GAMM 验证 + 敏感性。
2. **结合认知建模参数的联合分析**（06）：trial 级眨眼频率对 M3.1 隐变量（w、PE、学习率、策略切换等）的回归。

## 管线

| 脚本 | 作用 | 输入 → 输出 |
|------|------|------------|
| `01_data_prep.py` | 从 per-subject 的 `trial_summary.csv` + `blink_events.csv` + `trial_blink_metrics.csv` + `aligned_eye_latents.csv` 构建分析数据，合并并中心化 M3.1 隐变量 | → `output/analysis_ready_allblocks.csv`（4 block，1902 行）、`output/analysis_ready_fbround2.csv`（fb round 2 + 12 隐变量，780 行）、`output/tables/data_qc_summary.csv` |
| `02_descriptive.R` | 描述性：per-subject / 组级轨迹、block 比较、计数分布、QC | → `output/figures/descriptive_*`、`output/tables/descriptive_block_summary.csv` |
| `03_trend_glmm.R` | **核心趋势**：`blink_count ~ trial10 + trial10_sq + offset(log_duration)`，Poisson 主 + NB 稳健 + 随机斜率 | → `output/tables/trend_*.csv`、`trend_verdict.txt`、`output/figures/trend_*` |
| `04_gamm_validation.R` | GAMM 验证趋势函数形式 | → `output/tables/gamm_results.csv`、`output/figures/gamm_*` |
| `05_sensitivity.R` | QC 过滤 / 模型族 / jackknife / 极端被试 / theta 稳健性 | → `output/tables/sensitivity_*.csv` |
| `06_latents_glmm.R` | **联合分析**：trial 级眨眼频率 ~ 12 个 M3.1 隐变量（VIF 筛选 + 逐一加法 + 组合/替代/被试间模型） | → `output/tables/latent_*.csv`、`output/figures/latent_*` |
| `07_crossing_pe_blink.R` | **信念反转分析**：眨眼频率（次/30秒）~ crossing 二分 + PE × crossing 交互（trial 级 Poisson + 窗口级 LMM） | → `output/tables/crossing_pe_blink_results.csv`、`output/figures/crossing_blink_*` |
| `08_lr_valence_blink.R` | **学习率×效价分析**：反馈后眨眼频率 ~ lr_pos/lr_neg × reward(win/loss) 交互（4 窗口 LMM） | → `output/tables/lr_valence_blink_results.csv`、`output/figures/lr_valence_blink_*` |
| `09_reward_trial_blink.R` | **效价×试次分析**：反馈后眨眼频率的 Win−Loss 差异随试次的变化（线性+二次交互+简单斜率） | → `output/tables/reward_trial_blink_results.csv` + `_slopes.csv`、`output/figures/reward_trial_blink_*` |
| `10_reward_lr_covariation.R` | **共变关联**：lr_asymmetry 与效价眨眼差异的被试间相关（Pearson/Spearman） | → `output/tables/reward_lr_covariation.csv`、`output/figures/reward_lr_covariation.pdf/png` |
| `11_window_trend_blink.R` | **三窗口时序**：baseline/decision/feedback 眨眼率随试次趋势 + 窗口对比 | → `output/tables/window_trend_blink_results.csv`、`output/figures/window_trend_blink_{forest,trajectory}.pdf/png` |

## 关键定义与决策

- **眨眼事件清洗**（`01_data_prep.py` 的 `clean_blink_events()`）：① **合并相邻**——间隔 < 30 ms 的相邻事件合并为一次；② **按持续时间分类**——< 50 ms 删除（伪眨眼/噪声）、50–80 ms 标记 `review`（可疑，主分析纳入）、80–800 ms 保留（正常）、> 800 ms 标记 `long_blink`（闭眼/瞌睡，不纳入主分析计数）。清洗 QC 见 `output/tables/blink_clean_qc.csv`。
- **因变量** `blink_count` = 清洗后（review + normal，排除 < 50 ms 已删与 > 800 ms 长闭眼）与试次窗口重叠的眨眼事件数。
- **模型族**：fb round 2 经 `offset(log duration)` + `(1|subject)` 后无过离散（Pearson χ²/df≈0.53，NB theta→∞）→ **Poisson GLMM 为主**，NB 作稳健性。
- **试次窗口**：总试次计数窗口 = `[trial_start_time, trial_end_time]`（暴露 = trial_duration）；窗口级（baseline/decision/feedback/fb早中晚）在 `01_data_prep.py` 的 `compute_window_counts` 中另行计算。
- **结构共线性**：被试内 `lr_pos/lr_neg` 与 `w_time` 近完美共线（r≈−0.98/−0.99），只能通过替代模型或被试间 `_btw` 检验；`delta_w` 在第 60 试次为 NA（前向差分）。

## 运行

```powershell
cd "D:\2026project\dynamic lr in belief updating\眼动demo\analysis\blink_trial_analysis"
& 'C:/Users/HONOR/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe' 01_data_prep.py
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 02_descriptive.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 03_trend_glmm.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 04_gamm_validation.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 05_sensitivity.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 06_latents_glmm.R
```

## 结果摘要

- **试次趋势（清洗后）**：眨眼率随试次**单调线性上升**（RR=1.075/10 试次，p<0.0001；二次 p=0.100 不显著）。清洗前曾呈「倒 U 型」（二次 p=0.032），系 < 50 ms 伪眨眼污染所致；清洗后二次项消失，退化为线性上升。
- **隐变量联合分析**：所有 12 个 M3.1 隐变量在 BH 校正后与眨眼频率**无显著关联**（负面结果，全部 q_BH = .955）。详见 `output/analysis_report.md`。
- **信念反转（crossing）**：反转期间眨眼频率**无上升**，主分析反呈切换后下降趋势（RR=0.80，p=.071 边缘）；PE × crossing 交互不显著。详见 `output/analysis_report.md`。
- **学习率 × 效价**：win/loss 主效应不显著；fb_mid 窗口（500–1500ms）lr_pos×win 交互名义显著（β=−23.79，p=.046）、lr_neg 交互边缘（p=.068），未过多重比较校正（探索性）。详见 `output/analysis_report.md`。
- **效价 × 试次**：fb_mid 窗口效价差异随试次呈倒 U 型（二次交互 β=−1.07，p=.022 名义显著）；线性交互不显著、简单斜率不稳健（探索性）。详见 `output/analysis_report.md`。
- **共变关联**：被试间 lr_asymmetry 与效价眨眼差异无显著相关（Pearson 全 p>.66；feedback/fb_late 的 Spearman rho≈.47，p=.109 未达显著）。详见 `output/analysis_report.md`。
- **三窗口时序**：眨眼随试次上升主要来自准备期（baseline β=1.02, p<.0001）与反馈后（β=0.76, p=.0003），决策期无贡献（β=0.08, p=.75）。详见 `output/analysis_report.md`。
