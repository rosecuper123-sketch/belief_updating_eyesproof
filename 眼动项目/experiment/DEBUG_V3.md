## 第二轮真机测试（v3.2 调试分支）

先运行 `folder=probe_fonts_v3();`。不用连接 EyeLink，按空格切换三种字体，保存 PNG 与 fonts.txt。请对照实屏和 PNG，查看缺笔、换行、方框、字体回退。然后运行 `session=run_v3_debug('screens','quick','Microsoft YaHei');`，第三参数按实测结果替换，省略默认 SimSun。对比正常后用同字体跑 timing。核对完整指导语有无越界。

注视检测和基线均为相同静态十字。请在开始前口头说明“看到十字时请看中央，保持自然眨眼，不用刻意忍住。如有不适，请告诉主试。”没有新增眨眼惩罚或重试。segment_audit.csv 中 invalid_pupil_inside_blink 表示同眼设备标记内实际记录的无效瞳孔点，unknown_invalid_pupil_samples 表示标记外无效点，缺少时间戳的点另计。不要把设备标记等同于生理真值。

完成试次在 StopRecording 后分别保存 mouse_Txxx.mat，附 trial、block、attempt、stimulus、response、rects（投币和不投币矩形）。samples 每行依次为相对决策 Flip 的秒数、x、y、左键、任意键状态（鼠标），原点在屏幕左上，单位为像素。第一点是实际读数，不补造零时刻，重试废弃轨迹不保存。沿用原有轮询与点击规则，分析用 timing。trial_audit.csv 检查轨迹时间、终点、采样间隔和路径长度。反馈包包含轨迹 MAT。此版本未在真机验证。

# V3.1 EyeLink 真机调试专用说明

基于 `eyelink-v3` 的采集代码（ba3449f34c40987426bef50c6f8a41b239c7256e）。本分支仅用于主试/实验员测试，不用于正式被试数据采集；正式分支不改动。保留真实 EyeLink、PTB 同步测试、概率提示、奖励规则、鼠标、校准、现有刺激和阶段时序。quick 只减少试次数，仍保留每 20 次固定中奖数量、两轮中段各 30 秒休息及轮间 90 秒休息。两个种子与计划每次独立保存。

## 1. 启动

在 MATLAB 当前文件夹切换至「眼动项目/experiment」，确认 PTB、EyeLink、刺激文件均可用。不要启动 experiment1_A.m 作调试；请调用：

```matlab
session = run_v3_debug('screens','quick');
```

- screens：44 次，依次 2/20/2/20。截图每类仅保存首张（有反馈按区块×投注×中奖组合）。捕获窗口真实 frontBuffer，保存原始 PNG，不是重画界面。截图读取与写盘可能使阶段延长、改变 RT，不用于正式时序验收。
- timing：关闭截图；推荐先跑 44 次快速核验，再跑正式时长 140 次。

```matlab
session = run_v3_debug('timing','quick');
session = run_v3_debug('timing','full');
```

- 44 次按真实时间，相对简单操作约 8–12 分钟；140 次约 20–30 分钟（人工校准、选择、前后估计、反应与重试影响总时长）。两种模式均保留原 150 秒总休息，截图模式增加少量耗时。
- 不输入真被试号/人口学资料，调试固定为测试 0 号，Host PC EDF 用 D+7 位随机十六进制字符，输出在独立的 `v3_debug_local/<时间_UUID>/`。不写正式行为文件、EDF 目录或随机计划登记表。截图模式不会改变开奖计划或正式分支。
- 操作与正式程序一致。实际坐在设备前完成所有估计、选择与校准。无反馈回车开始，有反馈空格开始。
- 测试时交替投注/不投注，让中奖和未中奖各两种反馈尽可能出现；未覆盖组合会在报告里列出。两种无反馈确认页都要实际操作。尽量完成两轮选择、70%/30%概率提示、四次点估计和区间估计。
- 请在有反馈阶段的期待或反馈窗口、以及 ITI 自然眨眼数次；另安排一次刻意转开视线（非生理眨眼缺失），记录大概试次。另用 P 键测试尚未选择时的重新校准重试（避免有反馈之后重放）。眼动主机检查校准/验证误差、采样率、左右眼追踪、状态和 Host 上的 EDF 文件名。必要时用手机拍摄 Host PC 校准、验证页面；GetImage 只抓实验呈现机的画面，不保证覆盖 OS 鼠标/Host 屏幕。
- 若报错，记录具体阶段，不要删除本次目录；重新启动独立 session。ESC 退出、断连或传输失败会尝试抢救 EDF；不保证被中断的 trial 能完成。

## 2. 运行后核验

每次 session 自动保存：
- debug_config.mat、plan.mat、display.mat；
- behavior.mat（完成任务后先于 EDF 回传保存）、S00_B1.mat 等区块检查点；
- Dxxxxxxx.edf（真实设备传输）、diagnostic.log、matlab_console.txt；
- screenshots/*.png（screens 模式）。

用 SR Research 的 **EDF2ASC** 导出标准 GAZE ASC（必须同时包含样本和事件，不能仅导出事件或仅导出样本）。如果 EDF2ASC 已加入 PATH，Python 核验脚本会尝试自动转换；否则用 SR Research 工具手动转换，保存 ASC 到 session 内，或显式传路径。请确保 ASC 对应该 session 的 EDF，而非其他会话。

在 Windows PowerShell 或 CMD（实验目录）：
```powershell
py -m pip install numpy scipy
py audit_debug_v3.py "C:\实际路径\v3_debug_local\本次目录"
```

如没有 PATH：
```powershell
py audit_debug_v3.py "C:\实际路径\本次目录" --edf2asc "C:\实际路径\edf2asc.exe"
# 或者手动转换后
py audit_debug_v3.py "C:\实际路径\本次目录" --asc "C:\实际路径\本次目录\D1234567.asc"
```

只要转换文件缺失，就显示 INCOMPLETE 或 FAIL（而不是 PASS）。脚本不会使用伪造样本判断 EDF。报告核验：
1. 逐试次计划、选择、RT、开奖、奖惩、总分及四次概率估计。
2. 全局试次 ID、BLOCK_INDEX/阶段、重试编号、眼别、注视成功、成功/失败结果、记录起止、关键事件排序；调试额外 DBG_CHOICE 和 DBG_SCORE 打标与 MAT 对照。预期每个成功试次仅对应一条记录，重试单独统计。
3. PTB Flip 时长与计划；EDF 事件间隔与同一试次的 PTB 时差。使用相对间隔，不假设 MATLAB 与 EyeLink 同一时钟原点。默认设备调试容忍值 max(25ms, 2 帧)，EDF/PTB 比较至少 30ms。不等同于光电二极管测得真实屏幕起始时刻；截图模式不进行时序通过认证。
4. 以设备声明的采样率及各阶段标记时间决定理论采样数；报告唯一实际样本数、覆盖率、原始瞳孔有效率、原始 gaze 有效率、设备眨眼起点计数、重叠样本数、未被设备眨眼覆盖的无效已记录瞳孔样本、缺失/重复时间戳。未知缺失不能直接当生理眨眼；不作插值，不把可用率和原始有效率混为一谈。
5. 采样覆盖率低于 95% 或明显重复、命令失败、缺少 EBLINK 会提示复核；原始瞳孔有效率 70% 是调试提示，不是正式分析删除线。EDF2ASC 解析要求标准 GAZE 格式并识别 SAMPLES 眼别、RATE 行。

输出 audit.md（PASS / REVIEW / FAIL / INCOMPLETE）、trial_audit.csv、segment_audit.csv、attempt_audit.csv、debug_feedback.zip。若程序提前中断，最终 MAT 缺失是失败，而不是自动补全；可参考区块检查点和主机 EDF。报告 PASS 仅表示当前检查通过，不代表所有眼动生理数据质量都已认证。

## 3. 回传材料

把每个 session 的 debug_feedback.zip 发给协作者，再一起发送该 session 的原始 EDF 和 ASC（如允许分享）。ZIP 内含截图、诊断表、日志、测试 MAT 与计划，不自动包含 EDF/ASC；另附 Host 校准/验证照片（无身份信息）、机器分辨率/实际刷新率、设备型号、故障与眨眼操作试次。若没有 Python，先把整个测试 session 压缩发回即可。

完整 140 次调试数据另可使用项目原 V3.1 转换和预处理脚本进行真实瞳孔可用率验证（需匹配测试文件与完整 MAT；44 次不满足正式分析的140试次假设）。调试审计不替代 V3.1 的眨眼分类、掩蔽、插值；没有修改正式预处理规则。

## 4. 开发核验

在开发环境运行 `python test_debug_v3.py`：44 个合成成功试次通过；故意改错选择打标、试次成功标记丢失均被检出；缺少 ASC 不会给出通过。未执行 MATLAB/PTB 或物理 EyeLink 硬件。真机第一次运行仍需人工确认命令兼容、截图正确、实际校准/验证和 EDF 导出。
