# 信念更新眼动项目

本目录将原 `眼动demo` 与 `眼动script` 的资料统一整理。代码经过调用关系、版本差异及结果生成链核对后筛选；并非两个原目录的完整备份。整理日期：2026-12-13。

## 目录

|目录|内容与入口|
|---|---|
|[experiment](experiment)|唯一保留的当前实验实现；入口 `experiment1_A.m`，含依赖函数与六张刺激图片|
|[analysis/edf2mat](analysis/edf2mat)|项目自有 EDF 转换与增量转换程序|
|[analysis/eyelink_integrated_pipeline](analysis/eyelink_integrated_pipeline)|EDF 转换调用、瞳孔预处理和窗口分析|
|[analysis/alignment](analysis/alignment)|行为数据、M3.1 拟合、潜变量导出、眼动对齐；入口 `run_all.R`|
|[analysis/model_fitting](analysis/model_fitting)|对齐流程依赖的 `M3.1.stan` 与 R 包安装脚本|
|[analysis/pupil_trial_trajectory](analysis/pupil_trial_trajectory)|瞳孔分析步骤 01–26，以及选择性复核和绘图程序|
|[analysis/blink_trial_analysis](analysis/blink_trial_analysis)|眨眼分析步骤 01–11|
|[docs](docs)|实验方法、结果精简版、后续计划、版本选择证据及运行说明|
|[results/pilot_betting](results/pilot_betting)|两轮预实验投注率核验、第二轮逐试次时序图及结果摘要|
|[data/summary](data/summary)|去标识化的组级投注率数据|

## 阅读顺序

1. [实验与方法](docs/01_实验与方法.md)
2. [进展与结果](docs/02_进展与结果.md)
3. [后续计划](docs/03_后续计划.md)
4. [版本选择与证据](docs/04_版本选择与证据.md)
5. [运行说明](docs/05_运行说明.md)

## 版本状态

实验保留的是调用接口完整、包含 block 标记与中段漂移校正的当前维护版，不能据此认定所有历史被试都用过该版。主程序仍设置 `SkipSyncTests=1`，正式采集前须完成显示时序及硬件验收。目录名带 `final` 的旧版没有被直接当作最终版。

分析保留与已有报告对应的最终整理链。编号脚本分别回答不同问题，不是同一程序的多份版本；高级模型分析仍有收敛与样本纳入问题，结果按探索性解释。

源代码按字节保留，出处与 SHA-256 见 [SOURCE_MANIFEST.csv](SOURCE_MANIFEST.csv)。本次完成 Python 静态语法检查与文件完整性核对，未重跑 MATLAB 实验、Stan 拟合或全部统计分析。原始被试数据、拟合缓存、第三方工具箱及历史备份不纳入本目录；运行前须配置本地路径，不能视为开箱即用的复现包。
