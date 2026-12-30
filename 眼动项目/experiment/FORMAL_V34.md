> 本分支当前为 V3.4.1 兼容性修复版，请以 [FORMAL_V341.md](FORMAL_V341.md) 为准。以下仅为 V3.4 历史说明，不可按旧恢复操作执行。

# V3.4 稳健采集候选版（需真机验收）

从 V3.3 独立分支开发；任务及正式 10/40/10/80、随机种子/20试次中奖配额、屏幕文字和布局、反馈/基线/期待/ITI 目标时长、鼠标选择规则不改。EDF 仍使用 VERSION 3，MAT plan.acquisitionVersion=3.4。正式入口仍是 experiment1_A。沿用实验机原 v3_local、behavdata、eyedata 和随机序列登记，不覆盖旧被试。不要用故障被试编号自动重跑；本版没有自动续跑中断认知任务的功能。

## 更新和第一次操作

在测试目录切换到 eyelink-v34-robust 分支或下载该分支 ZIP，保留原刺激图片和依赖。MATLAB 当前目录切换到 experiment，运行 which experiment1_A -all、which runBlockDriftCorrection -all、which eyeV34 -all 确认均为本版。不要直接覆盖唯一采集目录。先用独立测试编号执行 test_v34_faults（MATLAB mock、不连眼动仪），再做真机流程。

正常校准改为低层非阻塞 Host 操作：Host Camera Setup / C / Calibration / V / Validation，主试检查网格、平均和最大误差，Host 接受验证结果后，在 **Display 端 Ctrl+F8** 结束本次 Setup。不要按 Host O 启动额外记录。Display 端显示 Host 目标，摄像头画面只在 Host。程序不会自动判断九点或五点 Validation 是否合格，F8 是主试对验证结果的确认；不应未验证便按 F8。Setup 等待上限 180 s。旧版 PTB 若不支持低层 TargetCheck，可在异常菜单 Ctrl+F7 使用 PTB 原生 Legacy 校准，返回后再 Ctrl+F8 确认；此兼容路径仍可能阻塞。原来 P 键重新校准仍保留。

中段漂移校正：先按空格开始，出现目标后 Host 接受目标或 Display 再按 Space；30 s 上限（前提是单次 MEX 调用本身能返回）。Display Ctrl+F8 跳过当前漂移校正（仅接受此前已验证的校准；下个试次仍做 Gate）；Ctrl+F9 重校准；Ctrl+F10 仅行为；Ctrl+F12 保存退出。操作后自动清理模式，等待有限时间，不再使用无限 KbWait 或嵌套无限重试。普通 BREAK/DRIFT 消息错误写日志不终止；核心事件发送失败标记当前 eye_invalid，下一试次边界进入恢复。恢复只能复用仍连接的同一打开 EDF，不自动重新 OpenFile/覆盖 Host EDF；如物理连接完全断开，先在 Host 恢复连接，F9 尝试重校准，不保证可重连。无法恢复则选择仅行为或结束。

## 紧急操作

| Display 主试组合键 | 功能 |
| --- | --- |
| Ctrl+F7 | 异常菜单/Setup 的旧版校准兼容路径（可能阻塞） |
| Ctrl+F8 | Setup 完成确认；漂移校正/异常菜单跳过（已有验证的旧模型才可跳过） |
| Ctrl+F9 | 恢复原连接与完整校准；决策中请求会在完整试次后执行 |
| Ctrl+F10 | 仅行为模式；保留原中奖计划、代币、鼠标轨迹；决策中请求在完整试次后执行 |
| Ctrl+F11 | 试次安全边界生成部分汇总；决策中请求排队 |
| Ctrl+F12 | 校准/恢复时安全退出；决策中未选择可退出，已选择则完成试次后退出 |
| Esc | 沿用正常退出/漂移取消语义 |

只有在指定校准/漂移/恢复或正式试次边界、选择轮询中这些键有效，不是 OS 级全局快捷键。依赖 MATLAB 能返回控制；底层 MEX、PTB 或 OS 真正卡死时组合键无法保证响应。此时不要再覆盖当前编号，保留 journal、Host EDF；必要时终止 MATLAB 后离线抢救。仅行为模式采用原 hold 时长的显示注视等待而非真实 gaze-contingent gate，日志 eye_status=behavior_only；这些试次不能进入主要眼动分析。恢复眼动后下一试次恢复原来的真实 Gate。

## 保存与核验

每个已选试次有阶段日志 trial_Txxx_pending.mat（choice / feedback / iti_done），已完整提交则有 trial_Txxx.mat（complete），含选择、RT、计划/实际得分字段、时间戳、鼠标和 eye_status；iti_done 代表行为完成但眼动停止尚未核验。写盘以同目录临时文件后替换，不能保证停电/硬盘故障下的持久性。完整试次另保留原 mouse_Txxx.mat、分块 MAT；checkpoint.mat 存最近已提交编号和分数。每个 Block 后、中段休息前、异常后保存 behavior_partial.mat。完整 behavior.mat 及旧 behavdata 副本先于 EDF 下载保存；EDF 暂存下载验证字节后发布，不覆盖既有文件。主试确认文件无误；失败请手动从 Host 导出。日志 eye_faults.tsv 保存异常、恢复、降级记录。部分选择/反馈记录不等于正式完整试次；特别是阶段日志 crash near Flip 时不能证明是否已看到反馈。

MATLAB 抢救： recoverV34('v3_local/S01')，为 V3.4 生成部分汇总（不覆盖 behavior.mat）。Python 离线： python recover_v34.py "v3_local/S01" 写 recovered_trials.csv；不自动复原中断实验或伪造未完成数据。V3.3旧被试仍应检查 Sxx_B*.mat、原鼠标文件、plan.mat 和 Host EDF，本脚本只读取 V3.4 journal。

完整审核： python audit_debug_v3.py "v3_local/S01" --asc "eyedata/S01.asc"。140 行行为完整与眼动完整分开解释。额外已关闭且没有试次相关标记的 START/END 仅 REVIEW（主试需核对是否校准）；无 TRIALID 但有核心试次标记、未关闭或正式试次缺漏仍 FAIL。只要有 eye_invalid / behavior_only 就不允许完整眼动 PASS；目前 run_v3.py 对此类 V3.4 数据拒绝按全眼动数据处理，后续单独制定部分眼动纳入规则，原有预处理计算不变。

## 测试结论与必须进行的真机测试

已执行 Python test_debug_v3.py、test_v34_offline.py（真实 Python 审计/抢救函数，合成输入）；正常 140 次通过，额外校准 interval REVIEW，孤立核心 marker FAIL，行为-only 完整行为但不通过全眼动审核，T101 崩溃抢救前100、iti_done 保留第101行为但眼动未验证，中奖序列错误拒绝。未执行 MATLAB/PTB/EyeLink 实际运行，test_v34_faults.m 是待实验电脑执行的单元测试。代码不是已通过真机认证的正式生产版。

1. 在 MATLAB experiment 运行 test_v34_faults，确认最后 PASS。
2. 用专用测试编号运行 session=run_v3_debug('timing','quick')，分别测试左/右眼 Host 校准 + Display F8、正常漂移 Space、漂移 Ctrl+F8、Ctrl+F9、Ctrl+F10/12。确保恢复后 Host 不自行启动额外 recording。
3. 另开测试编号，在中段漂移故意不接受目标，确认30 s后出现恢复菜单；试验 F8 跳过及 Gate、F9 重校准后继续，检查 T21 或 T101 未重复、得分和中奖计划一致。故意使用 F10 接着 F9，确认真实恢复、日志正确、完整行为与眼动部分缺失不混淆。勿对真实被试使用故障注入。
4. 用测试编号在中段安全退出，核对 behavior_partial.mat、checkpoint.mat、trial files、mouse files 和 EDF 是否存在；用 recover_v34.py 验证数量。
5. 确认一遍真实全长正式入口（不使用 screenshots），核对 audit.md、完整140/820窗口、鼠标/EDF 时序。新阶段写盘可能影响显示 timing，须确认实际时序仍在原 25 ms/两帧容差中；硬盘故障时不继续无保护数据采集。中文字体问题没有改动。
6. 只有正常模式全流程通过、故障恢复操作已验证后才切换正式采集。V3.3 保留，可回退。
