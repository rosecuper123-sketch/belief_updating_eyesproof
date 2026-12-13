# M3.1 行为模型到眼动数据：R/Python 本地工作流

本目录是一套教学型、可逐步运行的工作流。R 负责整理 MATLAB 行为数据、调用 CmdStan 拟合 M3.1、检查采样并导出逐 trial 潜变量；Python 负责把潜变量并入现有 EyeLink trial 表，并提供第一版探索性联合模型。

## 已确认的本机环境

- R：`C:/Program Files/R/R-4.5.3/bin/Rscript.exe`
- Rtools：`C:/rtools45`
- CmdStan：`C:/Users/HONOR/.cmdstan/cmdstan-2.38.0`
- 项目运行目录：`D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting`
- M3.1 只拟合第二轮反馈阶段的 60 trial。
- 当前默认样本：S11、S22、S23、S24、S25、S26、S28；根据 `data_valid_manifest.csv` 自动筛选 `include_primary` 和 `include_caution`。

> 单被试 smoke test 仅验证数据方向、模型编译和潜变量导出是否通畅。M3.1 是层级模型，单被试结果不能用于科学解释。

## 文件职责

1. `00_install_packages.R`：安装并检查 R 包、Rtools 和 CmdStan。
2. `01_build_group_mat.R`：读取逐被试 `.mat`，提取 `haveres2` 与 `estimation.point3`，生成 60-trial 组级 `.mat`、长表 CSV 和被试索引。
3. `02_fit_m31.R`：编译并拟合 M3.1，保存 fit、参数摘要、诊断、LOO。
4. `03_export_latents.R`：从后验抽样逐 trial 导出 `p_time/L_time/w_time/lr_pos_time/lr_neg_time` 及 PE、实际学习率、belief update、转变接近度和 `delta_w`。
5. `04_merge_eye_latents.py`：将潜变量与 EyeLink trial 表按规范化被试编号和第二轮 trial 序号严格合并。
6. `05_joint_analysis.py`：运行第一版探索性 pupil mixed model 与 blink GEE，并导出诊断和图。

## 第一步：准备目录

将本目录中的脚本复制到：

```text
D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting
```

保留该目录已有的 `M3.1.stan` 和 `data_behav/`。脚本输出写入其下的 `derived/`、`fits/` 和 `joint_analysis/`，不会改写原始 `.mat`。

## 第二步：安装并检查环境

在 PowerShell 中运行：

```powershell
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\00_install_packages.R'
```

关键概念：

- `library()` 只加载已安装包，不负责安装。
- `cmdstanr` 是 R 与 CmdStan 的接口；真正编译 Stan 的是 Rtools/CmdStan 工具链。
- 所有R包安装到项目私有的 `model_fitting/Rlib`，脚本会自动加载，避免RStudio与命令行使用不同用户库。
- 安装后应看到 CmdStan 路径和 toolchain 检查通过。

## 第三步：生成组级行为数据

### 3.1 单被试教学检查

```powershell
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\01_build_group_mat.R' `
  --subjects S22 `
  --tag smoke_S22
```

检查 `derived/smoke_S22_behavior_trials_60.csv`：应有60行；`choice` 和 `reward` 只能为0/1；`p0` 应等于该被试 `estimation.point3/100`。

### 3.2 当前7名有效被试

```powershell
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\01_build_group_mat.R' `
  --tag eye_valid7
```

核心输出：

- `derived/eye_valid7_group_behavior_60.mat`
- `derived/eye_valid7_behavior_trials_60.csv`
- `derived/eye_valid7_subject_index.csv`
- `derived/eye_valid7_build_qc.csv`

组级 MAT 中 `result` 的维度固定为 `[subject, trial, 2]`：第3维第1层是选择，第2层是二元中奖结果。进入 Stan 时才转置为 `[trial, subject]`。

## 第四步：拟合 M3.1

### 4.1 smoke sampling

```powershell
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\02_fit_m31.R' `
  --tag smoke_S22 `
  --mode smoke
```

该模式使用较短链，仅用于确认：模型能编译、无数据维度错误、fit 和 generated quantities 能保存。

### 4.2 7人正式探索性拟合

```powershell
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\02_fit_m31.R' `
  --tag eye_valid7 `
  --mode final
```

在解释参数前必须检查：

- `R-hat <= 1.01`；
- bulk/tail ESS 足够，重点参数建议均大于400；
- divergent transitions 为0；
- 达到最大 tree depth 的比例接近0；
- E-BFMI 无警告；
- posterior predictive choice probability 与真实选择率没有明显系统偏差。

`adapt_delta` 不是越高越好。只有确认 divergence 后才逐步提高；不能靠调整采样参数掩盖不可辨识性。

## 第五步：导出逐 trial 潜变量

```powershell
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\03_export_latents.R' `
  --tag eye_valid7
```

主文件为 `derived/eye_valid7_trial_latents.csv`。每个潜变量均保留后验均值、中位数和95%区间。派生量按每个 posterior draw 计算后再汇总，避免“先平均再相乘”的偏差。

策略变化主指标：

- `w_time`：连续策略2权重；主分析不二分。
- `transition_proximity = 4*w*(1-w)`：接近 `w=0.5` 时最大。
- `delta_w`：相邻 trial 的门控变化。
- `signed_pe/unsigned_pe`：结果与当前信念之差。
- `alpha_used`：该 trial 根据结果正负实际采用的学习率。
- `belief_update = alpha_used*signed_pe`。

## 第六步：与 EyeLink trial 表合并

先为联合模型安装Python依赖（只需一次）：

```powershell
& 'C:\Users\HONOR\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' `
  -m pip install -r `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\requirements.txt'
```

```powershell
& 'C:\Users\HONOR\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\04_merge_eye_latents.py' `
  --latents 'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\derived\eye_valid7_trial_latents.csv' `
  --eye-trials 'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\data_valid_group_analysis\data_valid_trial_level_merged.csv' `
  --output 'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\derived\eye_valid7_eye_latents_merged.csv'
```

脚本会把 `S24 (1)` 等EyeLink名称规范化为 `S24`，只保留 `feedback_round==2`，并强制检查每名被试恰有60行。任何重复键、漏配或额外被试都会报错停止。

## 第七步：第一版探索性联合模型

```powershell
& 'C:\Users\HONOR\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' `
  'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\05_joint_analysis.py' `
  --input 'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\derived\eye_valid7_eye_latents_merged.csv' `
  --output-dir 'D:\2026project\dynamic lr in belief updating\眼动demo\analysis\model_fitting\joint_analysis'
```

该脚本先完成两个最小模型：

- 瞳孔：随机截距 mixed model，检验 `w_time`，并控制 trial、unsigned PE、RT、gaze drift 和有效率。
- 眨眼：按被试聚类的 binomial GEE，检验同一组预测变量。

这一步是管线验证与效应方向探索，不替代后续的后验不确定性传播、全时程簇置换和敏感性分析。

## 常见错误

- `there is no package called ...`：先运行 `00_install_packages.R`，并确认使用的是同一个 R 4.5.3。
- `CmdStan path has not been set`：确认 `C:/Users/HONOR/.cmdstan/cmdstan-2.38.0` 存在。
- `haveres2 must be 60 x 4`：读到了错误实验版本或第二轮结构不一致，禁止静默截断。
- `mean_p must be strictly between 0 and 1`：`point3` 缺失或为边界值，需回查原实验记录，不能擅自替换。
- Stan 编译成功但采样很差：先看参数可辨识性、先验和数据编码，再考虑提高 `adapt_delta`。
- 合并后不是每人60行：优先检查被试编号和 `feedback_round/trial_in_block`，不能按行号直接拼接。
