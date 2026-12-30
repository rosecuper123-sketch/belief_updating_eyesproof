# V3.3.1 漂移 ESC 最小修复（待真机验收）

基于 eyelink-v33-formal，唯一改动的运行时代码为 runBlockDriftCorrection.m。
保留原 experiment1_A、response、noresponse、WaitFixation、计划、数据保存与预处理，
不引入 V3.4 的异步校准、恢复快捷键或新写盘机制；MAT 采集版本仍标 3.3。
用户可仅替换此一个 m 文件；先备份实验目录，不覆盖任何 v3_local/behavdata/eyedata 数据和计划登记。
使用 which runBlockDriftCorrection -all 确保 MATLAB 调用了新版。

## 正常使用

- 有反馈轮中段休息30秒后，到漂移校正提示页。Space 开始；ESC 跳过（未调用漂移或任何额外 EyeLink 指令），直接进入下一试次原注视检查。
- 漂移目标已出现时，在 Display（原生 PTB 键盘输入）按 ESC。使用 SDK 文档的单次同步调用 Eyelink('DriftCorrStart',x,y,1,1,0)，禁止 ESC 转入 Setup，不经封装函数重复漂移。不使用 V3.4 的 dtype=0 异步模式。
- Native 返回正常 Escape/terminate 状态时直接进入下一试次；其他错误或未知状态返回后，Display 提示检查设备，主试先确认 Host 正常模式且设备恢复，再按 ESC 继续。失败不是校准成功。后续仍执行原 StartRecording 和400ms真实注视检查。
- 正常漂移成功仍发送 DRIFT_CORR_END；可捕获的 Message 报错写 diagnostic.log，不终止程序。
- 未进入漂移、已取消/失败均记录本地 diagnostic.log，避免额外联系异常设备，不在 EDF 伪造成功 END。保留原 P 键手动完整校准。
- ESC 只在该漂移函数的提示页/原生漂移/失败提示页具有跳过含义。**30秒休息界面、正常实验试次内 ESC 仍是原来退出实验的键**。
- 若 SDK/MEX 本身彻底阻塞，任何同进程的 MATLAB 快捷键都无法保证响应。本版并非通用容错版，也没有实现 V3.4 的逐试次多阶段不可覆盖日志；不能承诺崩溃后继续或完整保存。

## 瞳孔大范围缺失时

先检查 Host 上瞳孔、CR识别，头位、遮挡、眼镜反光、相机对焦和照明。短眨眼无需校准；持续丢失不必强行禁止眨眼。
建议让已经出选择的试次完整执行反馈/ITI，在下一试次的中央注视检查阶段按 P。
V3.3 原始程序标记 RETRY/TRIAL_RESULT 1、停止该 attempt 的录制、进入标准校准；
按正常方式结束 Calibration AND Validation 后，在 Display 按原程序 KbWait 所需的任意确认键（建议短按空格，松开），重试同一正式试次。同一试次未接触反馈，原开奖与得分顺序不变。
若连续10秒不能满足注视条件，原代码也会自动启动重新校准。
不要在反馈、期待或ITI中按 ESC（可能导致终止），不要重放已经揭示的反馈。
若决策画面已显示但尚未点击，P 也可重试；这会导致该决策刺激额外呈现，优先等下一试次 gate，记录受影响 attempt。
主试记下被试、试次、时间、眼别、校准原因、是否调整阈值/头位等。尽量同眼、同阈值、同相机条件。重新校准前既有缺失不会被填补，后续新校准区间分别做空间质量与瞳孔漂移/尺度检查；不自动整人剔除。

## 测试（真实被试前使用测试编号）

1. MATLAB 空闲、未连接设备，运行 test_drift_v331。隔离临时 mock，测试前后清除对应函数，确保实验机旧文件不被误用。
2. session=run_v3_debug('timing','quick')。正常漂移，检查成功返回；第二个测试在漂移提示直接 ESC，检查下一试次正常；再单独测试漂移目标出现后 ESC，检查直接退出而不重复进入 Setup。
3. 观察 Host 端是否恢复正常模式，下一 trial 是否正常录制；按 P 测试重新校准（在 gate），核对同一编号的 RETRY、最终成功 attempt、未重复得分。若底层不返回，停止验收，保留已采集文件和 Host EDF，不继续正式收数。
4. 用原 V3.3 audit_debug_v3.py 核验完整数据；检查 diagnostic.log 的 DRIFT_NATIVE_RETURN/status、NOT_ACCEPTED、DRIFT_MESSAGE_ERROR。正常完整140条仍需真机验收。

开发环境无 MATLAB/PTB/真机；MATLAB mock 待实验机执行。源代码静态条件已核验，不代表真机通过。
