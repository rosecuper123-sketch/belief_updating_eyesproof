# V3.3 正式采集候选版

在实验电脑上把 MATLAB 当前目录切换到本版 experiment。用 which experiment1_A -all 和 which response -all 确认没有调用旧版。沿用原实验站的 v3_local 登记文件和已用编号，避免解压新版本后丢失查重历史。仅在一台采集机使用同一份登记表。原版中文显示问题未改动。

## 采集

运行 experiment1_A，输入 1–7 位数字编号（前导零按同一编号处理）。正式模式固定 10/40/10/80，真实 EyeLink，无截图。使用之前未用过的编号，失败后先保留现场文件和 Host EDF，避免覆盖数据。若需短测可另跑 session=run_v3_debug('timing','quick')，它走调试目录和测试编号，不能验证正式编号与保存路径。

正式采集建议先用专用测试编号在同一设备完整跑通。两种阶段均测试左右按钮、右键、按钮外按下拖入、松开后重新左击。只有鼠标全部释放后在按钮内新按下左键才提交。鼠标以决策 Flip 为时间原点，RT 取检出点击的同一次轮询时间，非硬件中断时刻。原有 10 ms 循环等待保持不变。重试只写最终成功轨迹。

以 01 为例，备份以下全部目录。

- v3_local/S01_plan.mat 为原有随机序列登记。v3_local/S01/ 内有 plan.mat、display.mat、debug_config.mat（profile 为 formal）、diagnostic.log、分块检查点及 mouse_T001.mat 至 mouse_T140.mat。
- v3_local/S01/behavior.mat 和 behavdata/EXp_sub01_*.mat 包含原行为字段与 mouseTrials。MATLAB 中 D=load('v3_local/S01/behavior.mat'); M=D.mouseTrials{1}; 查看 M.samples。五列依次为相对秒、X、Y、左键和任意鼠标键。坐标单位为屏幕像素。plan.acquisitionVersion 为 3.3，兼容原 VERSION 3 事件。
- eyedata/S01.edf 保持旧路径。核实传输成功，失败时从 Host 取回对应文件。诊断包含实验数据和本机路径，分享前脱敏。

## 离线核验

在 experiment 目录用 Python 3.10+ 运行（将 01 换成实际编号）。

    python -m pip install numpy scipy
    python audit_debug_v3.py "v3_local/S01"

自动寻找 eyedata/S01.edf 和同名 .asc。未安装 edf2asc 时手动导出同时含 GAZE 样本和事件的 ASC，再追加 --asc "eyedata/S01.asc"。只用同次 EDF 导出的文件。转换器非零返回码保留警告，应核对 edf2asc.log、转换总数及记录结束标记。

检查会话目录 audit.md 的状态，不能仅凭脚本退出成功判断。FAIL 检查具体错误，INCOMPLETE 先补齐 ASC，REVIEW 逐条复核警告。核对 trial_audit.csv 140 行，segment_audit.csv 正常 820 行，attempt_audit.csv 允许额外重试，成功试次编号必须唯一连续。用浏览器打开 mouse_preview.svg，绿色起点、红色终点。起点偏移超过 30 px 或首采样/轮询间隔超过 50 ms 仅为复核提示，不自动剔除。原始 EDF、ASC 另行保存，不在 debug_feedback.zip 内。

python test_debug_v3.py 是离线合成自测，故意注入错误时会打印 FAIL，以最后断言通过为准。不能替代真机校准、显示及正式入口测试。
