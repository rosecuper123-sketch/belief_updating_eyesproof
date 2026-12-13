# Pupil Trial Trajectory Analysis

瞳孔大小跨试次轨迹分析 — 第二轮有反馈试次（TRIALID 101-160）

## 目录结构

```
pupil_trial_trajectory/
├── 01_data_prep.py          # Python: 读取 aligned CSV → 被试内中心化 → 输出
├── 02_descriptive.R         # R: 逐被试+组级轨迹可视化
├── 03_lmm_trajectory.R      # R: 纯试次轨迹 LMM（三窗口）
├── 04_lmm_latents.R         # R: 加入 M3.1 潜变量的 LMM
├── 05_sensitivity.R         # R: 敏感性分析（QC/Jackknife/Spline）
├── 06_gamm_validation.R     # R: GAMM 验证（mgcv::bam）
├── output/
│   ├── analysis_ready.csv   # 分析用数据
│   ├── analysis_report.md   # 最终分析报告
│   ├── figures/             # 所有图表
│   └── tables/              # 所有模型结果表
└── README.md
```

## 运行方式

```powershell
cd "D:\2026project\dynamic lr in belief updating\眼动demo\analysis\pupil_trial_trajectory"

# Step 1: 数据准备
python 01_data_prep.py

# Step 2-6: R分析脚本（需先后执行）
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 02_descriptive.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 03_lmm_trajectory.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 04_lmm_latents.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 05_sensitivity.R
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 06_gamm_validation.R
```

## 核心发现

1. **试次轨迹**：三个瞳孔窗口均无显著的组级线性或二次趋势
2. **w_time（策略权重）在决策窗口显著正效应**（β=63.2, p=0.034）：策略越确定→决策期瞳孔越大
3. **trial 趋势在控制 w_time 后变为显著**：suppression 效应
4. GAMM 验证确认线性+二次假设充分，不存在隐藏的非线性轨迹
