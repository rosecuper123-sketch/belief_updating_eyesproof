# V3.4.1 兼容性与数据保护候选版

**未进行真机验收，不应直接用于正式被试。** 基于 V3.4，独立分支 eyelink-v341-compat。正常任务（10/40/10/80、20试次固定中奖数、两种子、刺激、字体、反馈、基线/期待/ITI 配置、鼠标选择规则及主要预处理）不变。MAT plan.acquisitionVersion='3.4.1'，EDF VERSION 3。校准操作流程相对于 V3.4 有意改变。阶段写盘和诊断日志可能增加眼动标记发送延迟；计时验收必须通过。

## 安装与正常流程

从分支下载完整 ZIP，解压到独立测试目录。原采集目录 v3_local、behavdata、eyedata 和中奖序列登记不得覆盖或删除。正式部署前保留原数据目录与登记文件，或在原采集目录只替换此分支修改的代码（不得用 ZIP 中的空目录覆盖数据）。在 MATLAB 当前目录 experiment，检查：
```matlab
which experiment1_A -all
which eyeV34 -all
which legacySetupV34 -all
which confirmEyeV341 -all
which runBlockDriftCorrection -all
test_v34_faults
```
所有路径应来自本版本，避免 MATLAB 路径上的旧文件影子。确认 mock PASS 后用非正式测试编号：
```matlab
session=run_v3_debug('timing','quick');
```
正常第一/第二轮校准：Display 提示“眼动设备需要调整”时这是**进入校准前的主试确认**，不是失败。Host 确认当前 EDF（见 edf_identity.mat）已打开、设备未在录制，在 Display 按 Ctrl+F9，进入原 V3.3 的 EyelinkDoTrackerSetup(el)。在 Host 正常 calibration/validation，检查平均/最大误差与各点；按原实验机已验证的方式退出 vendor setup（必要时 Display Escape）。待标准函数实际返回 Display 提示，确认 Host 仍为 idle、原 EDF 打开且 validation 合格，再在 Display 按 Ctrl+F8，开始实验。退出 vendor setup 与确认是两步。没有通过验证，不按 F8。不能保证 Host 端按键取代 Display 原生退出键。
 
中段：休息30秒后进入漂移提示。Display Space 执行标准 EyelinkDoDriftCorrection(el,x,y,1,0)，不自动嵌套校准或调用第二次漂移。Host 按正常方式接受/取消目标。标准函数返回后：Host 结果合格且 idle，Display Ctrl+F8 确认；Ctrl+F9 完整重校准（此后再按 F9 开始），F10 仅行为、F12 保存退出。也可在进入标准漂移函数前 Ctrl+F8（仅限仍经验证的既有校准），下一试次必须通过原 gaze gate。按 P 或 F9 要求进入完整校准流程。不要使用 Host O 额外开启 recording。

## 异常操作（主试在 Display 端）

- Ctrl+F8：在允许复用已有校准的操作界面，本地确认 Host 已 idle、原 EDF 已打开且既有校准仍有效；不发送 IsConnected/StopRecording/Command/WaitForModeReady。下一试次仍需 StartRecording、真实 gaze gate，不能保证设备已经恢复。初次校准未完成时 F8 不可跳过；在标准校准函数返回后 F8 则由主试确认本次新校准完成。
- Ctrl+F9（F7 同为兼容入口）：只有 Host 已由主试恢复并确认原 EDF 打开且 idle 才应使用；进入标准校准，不自动重新 OpenFile。初始 EyeLink 初始化失败且没有确认打开 EDF，F9 不会重连或覆盖文件，只能 F10/F12。
- Ctrl+F10：在恢复、校准前/返回后、漂移前/返回后、试次边界及选择/注视轮询中切换纯行为，终身（本次 run）生效，无任何 EyeLink 调用。若已录制该试次则标 eye_invalid；后续 behavior_only。未进入刺激的 gate 可重试；显示的注视等待时长按原 hold，非真实 gaze-contingent。主试在 Host 手动停止仍在进行的录制，保存/关闭原 EDF。如已降级，本次不重连，不能 F9 恢复；为避免不受控 EDF 分段及硬件再次异常。
- Ctrl+F11：安全试次边界生成部分汇总（决策内排队）。
- Ctrl+F12：恢复/校准前及返回后、漂移前及返回后、被试注视/选择轮询和试次边界：保存退出。尚未选择则不添加完成试次；已选择则完成这一试次再退出。异常退出不调用任何 EyeLink 清理/下载函数，Host 手动保留 EDF。Esc 保留原退出功能。
- 若设备已知不可用但需要单独采行为，主试可在 experiment1_A.m 中明确设置 behaviorOnlyStart=true（默认 false），不调用任何 EyeLink SDK，并保持真实任务和原中奖计划。正式眼动采集必须为 false。

**上述快捷键仅在 MATLAB 返回控制、相应轮询存在时有效，不是 OS 级热键。** 在标准 PTB 校准/漂移内部，先使用 vendor 的正常退出方式；若 MEX 原生阻塞或闪退，MATLAB 无法接收脚本快捷键，无法保证不间断续跑。须保存 Host EDF、结束异常 MATLAB 进程且保留原目录，换新测试/被试编号。不自动续跑或 replay 已曝光反馈。彻底隔离 MEX 原生崩溃需独立硬件通信进程，当前未实现。

## 数据保存和审查

- plan.mat、participant.mat、edf_identity.mat 在初始化眼动前写入；估计结果每次确认写入 estimation_partial.mat。
- 选择后、发送 RESPONSE_MADE/DBG_CHOICE 前立即写 trial_Txxx_choice.mat：选择、RT、鼠标轨迹、预计得分（有反馈时）。未完成反馈不当作完整行为。
- 反馈 Flip 后、发送反馈 marker 前写 trial_Txxx_feedback.mat（表示程序已调度反馈，非物理显示证据）。
- ITI 结束、发送 ITI_OFFSET / TRIAL_RESULT / CheckRecording / StopRecording 前写 trial_Txxx_iti_done.mat：行为流程已结束，眼动闭合未核验。
- 结束后写 trial_Txxx.mat、checkpoint.mat、mouse_Txxx.mat、分块 MAT。阶段文件**不覆盖、不删除**，各用同目录临时 MAT 写完整后再发布；仍不能保证停电/硬盘故障的持久性。日志中保存 journal_choice_s/journal_feedback_s/journal_iti_done_s，供时序复查。
- 眼动返回异常时隔离，不自动额外 StopRecording；先前仍可能有活跃记录，应由主试经 Host 手工处理。错误类/调用起止记录到 eye_faults.tsv，频繁 gaze polling 只记录 gate 开始及异常，不逐样本写磁盘。最后的 NATIVE_BEGIN 无 NATIVE_END/CALL_EXCEPTION 是潜在阻塞定位线索，不是确定的根因。
- 正常完成：先将 behavior.mat、旧 behavdata 副本保存，关闭 Display，再向仍为 eye 模式的 Host 尝试 EDF 下载一次，验证文件字节数，不覆盖原 EDF。异常/降级：不自动下载；从 Host 手动下载该原 EDF（见 edf_identity.mat），放入 eyedata 或 debug session，保留任何未完成下载文件。不要在 Host 删除数据或重复使用旧 EDF 名。 
- MATLAB recoverV34('v3_local/S01')；Python python recover_v34.py "v3_local/S01"。支持 V3.4 的旧 pending 文件及本版不可变 stage 文件。恢复 CSV 包含完成标志；仅有 choice/feedback 的不计作完整试次，iti_done 行为完整但眼动未核验。眼动有效性须 ASC 审核。
- 完整审核 python audit_debug_v3.py "v3_local/S01" --asc "eyedata/S01.asc"。正常模式要求行为/鼠标/EDF、ASC标记、试次时序均通过；有 eye_invalid / behavior_only 的不能成为全眼动 PASS。run_v3.py 防止降级数据无条件进入主眼动分析。原瞳孔与眨眼预处理规则不变。
- 及时保存 eye_faults.tsv、audit.md、segment_audit.csv、trial_audit.csv 和 MATLAB crash dump，如有。

## 现场验收顺序（只用测试编号）

1. test_v34_faults（mock 状态/异常、不可变日志；本文件在开发环境未执行，必须在实验机跑）。
2. quick timing 正常完整流程：标准校准→返回→F8；标准漂移→返回→F8；审查 ASC、鼠标、MAT、时序。
3. quick timing 在第一次中段漂移提示**未进入 SDK 前**按 Ctrl+F8，继续到下一试次；另开编号测试 F9 重校准。真实 gate 必须有效，不能跳过或重复有反馈试次。
4. quick timing 中段漂移提示按 Ctrl+F10（不是先让设备卡死），Host 手动停止录制、留住 EDF；完成流程，核验完整行为和鼠标，后半段 eye status 明确。F9 不应恢复本次眼动。另一次在校准前/真实 gate 进行 F10，确保不再调用 SDK。
5. quick timing 中段在提示按 Ctrl+F12：确认退出、部分 summary、已完成 trial 文件、Host EDF，运行 recover_v34.py。不要故意在真实被试上断线。
6. 若要验证硬退出防护，专用测试编号完成若干 trial 后，在安全的休息界面结束 MATLAB 进程，按 Host 流程保存 EDF，核对不可变文件完整性。不要故意损坏设备。
7. 正常全长正式入口 experiment1_A，一次 140 试次全流程（不用 screenshot profile），确认正式 audit PASS、无新增异常及原目标时序符合容差（25 ms 或2帧，取较大值）；特别检查 response/feedback marker 与 MAT 时间和日志写盘延迟。任何异常须先调查再上线。
 
## 开发侧测试

通过 Python test_v341_static.py（源码合同检查）、test_debug_v3.py（合成正常及错误审计）、test_v34_offline.py（V3.4.1 140试次合成全流程；多余闭合校准 REVIEW，孤立任务标记 FAIL，降级行为完整但眼动 FAIL；T101 在反馈前后及结束时的部分恢复；旧 pending / 新不可变阶段；错误中奖序列拒绝）。Python 编译检查通过。没有 MATLAB、PTB 和真实 EyeLink 环境，未运行 MATLAB mock、未执行真正的实验 GUI、未验证原生库故障是否解除；不得将这些测试说成真机通过。
