# exp_ver4 更新日志

## v010 — 2026-06-11: 修复 dummy 校准 ESC 后卡死 + 回退 P键 reclaim

### 问题
人工验证时，进入 dummy 校准模式后按 ESC 键退出，程序卡死（`KbWait` 永久阻塞）。

### 根因
`EyelinkDoTrackerSetup` 在 dummy 模式下有自己的键盘处理循环。用户按 ESC 退出校准后，ESC 按键事件未被完全消费。紧接着 `KbWait` 检测到残留的按键释放事件，但 PTB 的键盘状态机与 EyeLink 的键盘处理已冲突，导致 `KbWait` 陷入等待所有键释放的死循环。

### 修复

**1. 正式校准（experiment1_A.m 2处）**
 `KbWait` 替换为 `while KbCheck; end` 冲刷 + 显式空格键等待循环 + 视觉提示"校准完成，按空格键继续"

**2. P 键重校准（全部文件 12 处）**
 撤销 v009 在 P 键校准前添加的 `Screen('FillRect')` / `Screen('Flip')` reclaim（试验中清屏会破坏画面连续性），改为校准后仅 `while KbCheck; end` + `WaitSecs(0.2)` 冲刷键盘缓冲区。

**3. WaitFixation.m**
 reclaim 移至校准**之后**执行（先冲刷, 后清屏, 再重置注视状态），确保循环下次迭代能正确重绘注视十字。

### 涉及文件
| 文件 | 改动 | 处数 |
|------|------|:--:|
| experiment1_A.m | 正式校准: KbWait→flush+space-wait | 2 |
| | P键校准: 移除reclaim→flush | 4 |
| experiment1_A_autorun.m | 同步校准修复 | 2 |
| choosename.m | 移除reclaim→flush | 2 |
| noresponse.m | 移除reclaim→flush | 2 |
| response.m | 移除reclaim→flush | 3 |
| WaitFixation.m | reclaim后移+flush | 1 |

### 验证
`experiment1_A_autorun` 全流程通过（61.7s），校准环节无卡死。

---

## v009 — 2026-06-11: EyeLink 校准行为对齐教程代码 (newexp3_ac / eyelink_template_usable)

## v009 — 2026-06-11: EyeLink 校准行为对齐教程代码 (newexp3_ac / eyelink_template_usable)

### 问题诊断
对比教程代码（newexp3_ac.m + eyelink_template_usable.m）与实验代码（experiment1_A.m），发现以下差异导致校准环节行为不一致：

| 差异项 | 教程 | 实验 | 影响 |
|--------|------|------|------|
| Beep 参数 | 6 个 beep 显式启用 | 全部缺失 | 校准全程静音 |
| backgroundcolour | [0 0 0] 黑色 | [128 128 128] 灰色 | 校准点对比度不足 |
| calibrationtargetcolour | [255 255 255] 显式白色 | 未设置 | 目标颜色不确定 |
| calibrationtargetsize | 1 | 2.5 | 目标过大 |
| calibrationtargetwidth | 0.5 | 1 | 线宽过粗 |
| msgfontcolour | white | [0 0 0] | 提示文字不可见 |
| Display PC Reclaim | — | P键重校准处缺失 | overlay残影/按键无响应 |

### 修复内容

**1. experiment1_A.m L70-86 — el 参数全面对齐**
- `backgroundcolour` → `[0 0 0]`（黑色）
- `msgfontcolour` → `[255 255 255]`（白色）
- 新增 `imgtitlecolour = [255 255 255]`
- 新增 `calibrationtargetcolour = [255 255 255]`
- `calibrationtargetsize` → `1`，`calibrationtargetwidth` → `0.5`
- 新增 6 个 beep 参数（频率/振幅/时长均对齐教程验证值）

**2. 所有 P 键重校准处添加 Display PC Reclaim**

在 `EyelinkDoTrackerSetup(el); KbWait;` 前添加灰底 Flip，确保校准返回后 Display PC 由 PTB 控制，避免 EyeLink overlay 遮挡。

| 文件 | 修改位置 | 处数 |
|------|----------|:--:|
| experiment1_A.m | 欢迎/规则/过渡/第二轮规则等待循环 | 4 |
| choosename.m | 机器选择循环 + 确认后等待 | 2 |
| noresponse.m | 回车等待 + 决策期鼠标循环 | 2 |
| response.m | 空格等待 + 决策期鼠标循环 + 本轮结束等待 | 3 |
| WaitFixation.m | 注视点循环内 P 键 | 1 |

> 注：experiment1_A.m L266-267 / L517-518 的两次正式校准在之前版本已有 reclaim，无需修改。

### 备份位置
`backup_20260611_calibration_fix/` — 包含全部 5 个被修改文件的原始副本

## v008 — 2026-06-10: 1080p 实验室专用优化

### 修改方案
移除 sc 缩放因子，直接针对 1920×1080 实验室显示器设定绝对值。

### 字号调整
| 参数 | 旧值 | 新值 | 占屏高 |
|------|:--:|:--:|:--:|
| textSize | 65 | **45** | 4.2% |
| label_fontsize | 50 | **35** | 3.2% |
| prob bold | 80 | **55** | 5.1% |
| 注视提示 | 30 | **22** | 2.0% |
| 十字 armLen | 35 px | **26** px | — |

### 反馈行间距修复（response.m）
行间距不足导致文字重叠。`0.40 / 0.48 / 0.56`（原 0.40/0.45/0.50），间距从 54px 增至 86px。

### label_y 防截断
`label_y = max(Rect(4)*0.05, textSize + 15)` 确保顶部 60px 安全距离。

### 涉及文件
| 文件 | 修改 |
|------|------|
| experiment1_A.m | textSize=45, bold=55, label_fontsize=35, 移除 sc |
| choosename.m | 移除 sc, bold=55 |
| noresponse.m | textSize=45, label_fontsize=35, label_y 修正 |
| response.m | textSize=45, label_fontsize=35, label_y 修正, 反馈行间距 0.40/0.48/0.56 |
| WaitFixation.m | armLen=26, TextSize=22, 移除 sc |
| test_screenshots.m | 同步更新 |

---

## v006-v007 — v007 sc 方案（已废弃，仅 v006 修复保留）
## v001-v005 — 见 exp_ver3 iter_skills.md
