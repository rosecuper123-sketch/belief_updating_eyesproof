# V1.0 正式眼动、行为、鼠标及计算模型分析流水线

独立于 experiment，不改变采集程序或旧版预实验 analysis。以 V3.3/V3.3.1 为正式口径，10/40/10/80，第一轮 70%→70%、第二轮 30%→60%。V3.4/3.4.1 若有同等完整字段可尝试读取，但未真机验证。其他中奖率条件应分别配置 config.json 和输出目录，不能混用配额。原始数据绝不上传 GitHub。

## 1. 每日批处理

保留原采集目录及备份：

    raw/
      v3_local/S202/plan.mat
      v3_local/S202/behavior.mat
      v3_local/S202/debug_config.mat
      v3_local/S202/display.mat
      v3_local/S202/S202_B1.mat ... S202_B4.mat
      v3_local/S202/mouse_T001.mat ... mouse_T140.mat
      eyedata/S202.edf
      eyedata/S202.asc
      behavdata/EXp_sub202_....mat

优先用 v3_local/Sxxx；若仅有最终 behavdata 备份，manifest 的 session 可直接指向该 MAT（须含 plan、log1–4，mouseTrials 可单独缺失）。仅有检查点可回收具有完整行为和 ITI 结束证据的试次，不将未填充值当不投注。没有完整冲突轮或初始估计则不进入模型拟合。只有 EDF 时，用官方 EDF2ASC 导出包含 GAZE samples + events 的完整 ASC；必须与 MAT 同次。可选 --edf2asc 指定本机转换器；失败/超时记录警告，仍处理行为。不要将 EDF 转换失败的 ASC 直接用于分析。

在本目录执行（Windows 路径加引号）：

    python -m pip install -r requirements.txt
    python test_pipeline.py
    python preprocess.py discover "D:/eye_data/raw" "D:/eye_data/manifest.csv"
    python preprocess.py run "D:/eye_data/manifest.csv" "D:/eye_data/output"

新被试默认 review，先 run 生成质检报告，人工检查后将 manifest 的 decision、eye_decision、mouse_decision 分别改为 include/review/exclude，再 run。session 为会话目录或最终 MAT；asc/edf 路径可留空；相对路径以 manifest 为准。decision 决定行为及对齐分析；eye_decision 单独排除眼动不影响行为，mouse_decision 同理。notes 记录原因。重复会话人工确认，不自动选择最新。追加被试重复 discover 和 run，保留已有登记；缓存按源文件 SHA256、配置、代码及人工决定检测更新，--force 强制重算，聚合表每次全量重建，避免旧被试遗留。不同配置使用不同输出目录。

人工试次级排除（只降级纳入标记，不修改有效率，不强行纳入 QC 失败数据）：复制 overrides.example.csv，modality 可为 behavior/eye/pupil/blink/mouse，reason 必填。

    python preprocess.py run manifest.csv output --overrides overrides.csv
    python preprocess.py run manifest.csv output_strict --strict-blink

## 2. 预处理及质量控制

- 唯一键 subject + trial_id（1–140），block_index 1..4，trial_in_block 1..10/40/10/80。反馈窗均由 Host 消息对齐，核对 MAT/PTB 时长、选择、中奖、代币、attempt、EYE_USED、TRIAL_RESULT 与 START/END，仅用成功 attempt；重复成功不自动选。允许额外校准记录，忽略记录区间外的数字校准系数，记录内非单调/重复时间戳及坏布局拒绝该记录。重复中奖序列/种子仅标记复核。行为、瞳孔、眨眼、鼠标独立 QC。
- 半开间隔，原始有效率=有限且正瞳孔样本/理论采样数；coverage=真实样本时间戳/理论采样数；另存 observed 分母的有效率。原始有效率永不由插值修改。
- 优先设备 EBLINK：同眼、50–500ms、事件中至少一个失效样本、不含长时丢失或缺失时间戳，认定 probable_blink（并非已证明生理眨眼）；仅按事件起始计数，跨窗口不重复计数。不确定或超长另列 possible_blink/tracking_loss。严格敏感性额外要求缺失≥50%且两端形态证据。
- 双侧各掩蔽50ms，可信眨眼含 padding 总缺口≤500ms 时才允许插值；未知缺失≤150ms；≥500ms连续失效及时间戳缺失不补。必须两端有效，不跨 gate/baseline/decision/expect/feedback/ITI 或试次边界。分段51ms中位平滑；相邻有效点相对跳变默认3%/ms为伪迹候选。这替代旧 V3.1 的全局 MAD/绝对速度与250ms平滑，是候选规则，非通用文献阈值，须看真实波形及做敏感性。
- 每窗独立 QC：coverage≥95%，插值后可用≥70%，理论样本中插值≤30%；另存80%敏感性。完全相同的 X/Y/pupil 持续≥250ms 标记 review 并暂不纳入该窗口，不能据此断定设备停滞；结合 gaze SD、跳变、录像复核。
- 眨眼 QC：coverage≥95%，有效观察时长≥窗口80%，无未配对 SBLINK、无异常长相同记录；有效观察时长=实际有效瞳孔观测（排除伪迹/长丢失/不确定事件）+可信眨眼核心，不含其他缺失。Poisson/NB offset=log(exposure seconds)。只有有效观察窗内计数为0才可解释为未眨眼。持续图像追踪问题不能一律视为生理眨眼。
- 反馈主要瞳孔：反馈前500ms（期待期）基线，反馈后500–1500ms平均变化百分比，同时保存减法校正；0–500ms、1500–1950ms及50ms分箱反馈时间过程为次要。决策期刺激前500ms基线，控制RT。各被试各 block 该指标至少50%试次有效才进入主要分析（候选阈值，真实数据盲于结果审核后冻结）。眨眼反馈窗是完整反馈实际时段。校准 epoch、眼别、设置签名用于分段，校准前后不能粗暴比较原始面积；视频等未记录的物理变化须人工标注。校正比值不是照明/镜片混杂的万能修复。
- 鼠标：核对 MAT/独立轨迹一致、五列、相对秒、RT/Flip、最终新左键及正确矩形、无更早有效点击；首采样/最大轮询间隔≤50ms、起点偏差≤30px作为候选 QC。根据按钮几何归一化，产生0–100%时长轨迹、路径长度、效率、向未选选项偏移、相对起终点连线最大偏差/绝对偏差积分、方向反转、运动开始时间。鼠标是探索性指标，须考虑运动风格与RT，不能当作直接信念读数。

## 3. 输出文件

| 文件 | 用途 |
|---|---|
| session_status.csv, issues.csv, attempts.csv | 批处理状态、异常、额外记录区间和重试 |
| behavior.csv, estimation.csv | 140计划行/被试，行为有效性及四次显式概率估计 |
| eye_trial.csv, eye_windows.csv | 对齐状态、同眼分段、各阶段原始/处理后有效率及指标 |
| blink_events.csv, gaps.csv, calibration.csv | 设备事件分类、缺失区间与处理原因、校准/阈值消息 |
| mouse.csv, mouse_curve.csv | 鼠标质检、轨迹指标、合格的归一化轨迹 |
| pupil_curve.csv | 反馈相对时间50ms分箱、基线校正及有效性 |
| subject_qc.csv, phase_qc.csv, sequence_qc.csv | 被试、阶段、随机计划质检 |
| analysis_ready.csv | 统一 trial-level 表，独立的纳入标记及模型 eligibility |
| behavior_first_last.csv, behavior_tests.csv, belief_prepost.csv | 冲突轮前后10试次配对、分别判断向50%和真实最优策略靠近、显式前后估计 |
| trajectories.csv/png, *_curve_summary.csv | 按试次和事件时间的初步描述；被试层聚合并保留 N |

第一/第二轮均描述，主推断为 block4。贝叶斯预测投注概率来自后验，不能把 Bernoulli RNG draw（y_pred）或信念 p_time 直接当作投注概率。前后10配对 t 为探索性；真实60%环境、风险中性、对称盈亏时最优策略为投注，而不是50%投注。跨试次有效被试数可变。

## 4. M3.1 建模与对齐

原预实验 model_fitting/M3.1.stan 原样复制。p0=第二轮显式估计 point3/100，冲突轮完整80试次行为独立于眼动拟合；p0=0/1不擅自截断；p0=.5的证据L恒0，门控难以识别，报告及做敏感性。k默认10；实际代码 tau 上限3、theta上限60，不按旧注释中10误读。反馈前 p_t/L_t/w_t 与双学习率决定投注；反馈后 PE、alpha_used × PE 是 logit 空间更新，另存概率空间变化与门控变化。投注概率=sigmoid(tau*logit(p_t))，不以当前反馈变量预测当前反馈前行为。

安装 CmdStanPy 及 CmdStan（C++工具链自行准备）：

    python -m pip install cmdstanpy
    python -c "import cmdstanpy; cmdstanpy.install_cmdstan()"
    python model.py fit output/analysis_ready.csv output/fit_smoke --smoke
    python model.py fit output/analysis_ready.csv output/fit
    python model.py align output/analysis_ready.csv output/fit

smoke只检查编译采样，不输出可使用的正式对齐；正式4 chains×2000 warmup+2000 sampling，自动检查 Rhat≤1.01、bulk ESS≥400、零 divergent、零 max treedepth hit。未通过不自动对齐。仍需检查后验预测、参数可识别性、模型恢复和先验敏感性。输出 trial_latents（mean/95% CrI），participant_parameters、crossing_summary（w≥.5与学习率偏差符号反转分开，未发生者报告概率），latent_draws_subset（30个完整后验样本供不确定性分析），model_trajectory（观测和模型预测）及 analysis_with_latents.csv。对齐验证行为哈希/唯一键，新被试或行为改变需重拟合；仅改变眼动筛选可重新 align。固定双学习率、无门控等竞争模型及模型恢复仍需后续进行，不能仅凭 M3.1 拟合证明存在门控。

## 5. 初步生理推断

    Rscript inference.R output/fit/analysis_with_latents.csv output/fit/inference

安装 R 包 lme4、lmerTest。当前环境没有 R/Stan 编译工具，R 脚本尚未执行。
1. 核心：反馈瞳孔百分比 LMM、反馈眨眼次数 Poisson GLMM（NB敏感性）；被试内中心化 w × 名义先验一致性，控制 w 被试间均值、试次及平方、中段休息、投注和RT。两主要交互 Holm 控制；随机截距及一致性随机斜率。保留奇异、收敛、过离散标记，随机截距敏感性不偷偷替代主模型。
2. 次要：绝对PE及更新绝对值，检查有效更新是否提供 PE 之外的信息；学习率偏差作为门控的替代指标，避免结构共线。单条件中奖与先验一致性共线，不并列。检查 QC 是否依赖反馈/门控。
3. 决策前：选择不确定性、门控过渡接近度解释 RT、鼠标竞争和决策瞳孔，不泄漏当前反馈。关联支持计算变量与生理反应的一致性，而不能证明唯一机制。
4. 进一步确认：后验均值回归仅初步，latent_draws_subset 可用于重估斜率或联合建模传播不确定性；比较70/80%阈值、设备宽松/严格眨眼及不同插值参数。检查共线和跨试次自相关，必要时被试聚类bootstrap、随机斜率、AR/GAMM和样本外预测。个体 crossing 对齐及条件差异作为二级分析，不限于已 crossing 被试而引入选择偏差。不要根据显著性反选阈值。

## 6. 验证边界

test_pipeline.py 是合成数据测试，不是真机结果；覆盖140试次、额外校准记录、单眨眼一次计数、缓存重复运行、错误试次与其他模态隔离、眼动全缺失、320ms设备眨眼允许插值、未知缺失不补、长缺失、刺激切点、时间戳丢失及 M3.1 确切递推和键对齐。已用两份真实 quick debug ASC 验证记录级解析，但正式三模态真实数据尚需本地首次验收；不要将44试次调试数据作为正式数据。预处理、初步描述、后验对齐均可独立运行，不自动生成科学结论。

后验抽样敏感性脚本（额外 R 步骤，随机截距探索模型，尚未在本机执行）：

    Rscript posterior_sensitivity.R output/fit output/fit/inference

每个保留的联合行为后验抽样分别重算个体内中心化门控、拟合瞳孔/眨眼交互斜率，报告成功拟合数量、斜率分布及同方向比例。这不是完整的联合贝叶斯生理模型，抽样间分布不等于生理斜率的可信区间。
