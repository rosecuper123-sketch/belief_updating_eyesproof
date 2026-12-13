# 行为-眼动对齐工作流 (Alignment Workflow)

将 M3.1 模型拟合 → 潜变量导出 → 眼动窗口提取 → 行为-眼动对齐 整合到单一管线。

## 目录结构

```
alignment/
├── config.py                  # 窗口定义与全局配置
├── 01_build_group_mat.R       # 构建组级行为数据 .mat
├── 02_fit_m31.R               # M3.1 层级贝叶斯拟合
├── 03_export_latents.R        # 导出逐 trial 潜变量
├── 04_extract_eye_windows.py  # 按新窗口定义提取眼动指标
├── 04_extract_all_subjects.py # 批量运行 04 于所有 manifest 被试
├── 05_align_eye_latents.py    # 对齐潜变量与眼动数据并保存
├── run_all.R                  # 主控脚本（R 驱动全流程）
├── requirements.txt
├── derived/                   # 行为/潜变量中间输出
├── fits/                      # Stan 拟合结果
├── aligned/                   # 最终对齐数据
└── Rlib/                      # 私有 R 包
```

## 窗口定义（根据实验程序修正）

| 窗口 | 锚点 | 时间范围 | 说明 |
|------|------|----------|------|
| 基线 | `fix_onset_time` | [0, 1000] ms | WaitFixation 通过后屏幕中央呈现十字的 1s，锚点为 FIX_ONSET 消息时间 |
| 决策 | `stimulus_onset_time` | [0, RT_ms] | 选项呈现到被试选择（动态 RT 窗口），锚点为 STIMULUS_ONSET |
| 反馈 | `feedback_onset_time` | [0, 2000] ms | 反馈刺激呈现的 2s，锚点为 FB_ONSET 消息时间 |

基线校正：决策和反馈窗口均减去基线瞳孔均值。

## 使用方法

### 全流程

```powershell
cd D:\2026project\dynamic lr in belief updating\眼动demo\analysis\alignment

# 完整运行（从行为数据到对齐输出）
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' run_all.R --tag alignment --mode final
```

### 分步运行

```powershell
# Step 1: 构建行为数据
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 01_build_group_mat.R --tag alignment

# Step 2: 拟合模型
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 02_fit_m31.R --tag alignment --mode final

# Step 3: 导出潜变量
& 'C:\Program Files\R\R-4.5.3\bin\Rscript.exe' 03_export_latents.R --tag alignment

# Step 4: 提取眼动窗口（全部被试）
python 04_extract_all_subjects.py

# Step 4: 提取眼动窗口（单个被试）
python 04_extract_eye_windows.py --subject S22

# Step 5: 对齐潜变量与眼动数据
python 05_align_eye_latents.py
```

## 输出

- `aligned/aligned_eye_latents.csv`：完整对齐数据（每人 60 trial）
- `aligned/<subject>_eye_windows.csv`：逐被试眼动窗口指标
- `aligned/alignment_qc.csv`：对齐 QC
- `derived/alignment_trial_latents.csv`：逐 trial 潜变量
- `derived/alignment_group_behavior_60.mat`：组级行为数据
