function eyelink_template_usable(subjID, dummymode)
%
% eyelink_template_usable — 可用的 EyeLink 实验模板
%
% EyeLink 设备控制部分完全复刻 304A 实验室通过的祖传代码模式。
% 行为实验部分分离为独立的 runExperimentTrial 函数，用户替换即可。
%
% USAGE:
%   eyelink_template_usable(subjID, dummymode)
%       subjID     : integer subject ID (used for EDF filename)
%       dummymode  : 0 = real tracker, 1 = dummy (mouse as gaze)
%
%   eyelink_template_usable(1, 1)   % dry-run subject 1 in dummy mode
%   eyelink_template_usable(5, 0)   % run subject 5 with real tracker
%
% STRUCTURE — 复刻祖传代码的 EyeLink 控制流程:
%   STEP 1  — EDF file name
%   STEP 2  — Psychtoolbox graphics window (标准 PTB 配置)
%   STEP 3  — [行为实验准备] 加载刺激材料、显示指导语
%   STEP 4  — EyeLink 初始化 (EyelinkInit(dummymode,1) + EyelinkInitDefaults)
%   STEP 5  — 配置 tracker (祖传代码的最小配置模式)
%   STEP 6  — 校准 (EyelinkDoTrackerSetup + KbWait)
%   STEP 7  — 试次循环 (StartRecording → runExperimentTrial → StopRecording)
%   STEP 8  — 关闭 EDF、接收文件
%   STEP 9  — 清理
%
% 与祖传代码对比的关键复刻点:
%   - EyelinkInit(dummymode, 1)  — 第二个参数=1，使用 PTB 集成
%   - 最小配置: link_sample_data / link_event_data / link_event_filter / saccade thresholds
%   - saccade_velocity_threshold = 30 (祖传值)
%   - EyelinkDoTrackerSetup(el) + KbWait — 校准后手动按键确认
%   - 不使用 EyelinkDoDriftCorrection，使用完整校准作为重校准手段
%   - Eyelink('StartRecording') 直接调用，之前不设 set_idle_mode
%   - 提供 NewFloatSampleAvailable / NewestFloatSample 的在线注视点轮询
%   - Host PC 屏幕绘制: clear_screen + draw_box
%   - cleanup 使用 EyeLink 工具箱内置函数
%
% 行为实验分离:
%   runExperimentTrial(window, el, trial, trialData, h) 是占位函数。
%   用户替换此函数以实现自己的实验逻辑。
%   参数 h 是一个 helpers struct，提供了安全的 EyeLink 操作封装:
%     h.sendMsg(fmt, ...)          — 发送 EDF 消息 (自动容错)
%     h.getGazeSample(eye_used)    — 轮询最新注视样本 [gx, gy, pa]
%     h.checkRecording()           — 检查录制状态
%     h.hostClear()                — 清除 Host PC 屏幕
%     h.hostBox(rect)              — 在 Host PC 画矩形框
%     h.hostCross(x, y)            — 在 Host PC 画十字
%     h.doCalibration()            — 重新校准
%     h.dummymode                  — 0=真实眼动仪, 1=dummy 模式
%     h.extra                      — 用户自定义数据容器 (如 texMap, 实验参数等)
%     h.escKey, h.spaceKey         — 按键码
%     h.winWidth, h.winHeight      — 窗口尺寸
%     h.xCenter, h.yCenter         — 屏幕中心
%     h.white, h.black             — 颜色索引
%
% DEPENDENCIES:
%   Psychtoolbox 3, EyeLink Toolbox on MATLAB path
%
% KEY BINDINGS:
%   ESC   — 立即中止实验，保存已收集数据
%   Space — 接受校准目标 / 确认
%

%% ====================================================================
%%  PRELIMINARIES
%% ====================================================================

if nargin < 2
    dummymode = 1;
end
if nargin < 1
    error('Usage: eyelink_template_usable(subjID, dummymode). subjID is required.');
end

if ~IsOctave
    commandwindow;
else
    more off;
end

rng(subjID);

expDir = fileparts(mfilename('fullpath'));

KbName('UnifyKeyNames');
escKey   = KbName('ESCAPE');
spaceKey = KbName('space');

autoSaveInterval = 10;
backupFile = fullfile(expDir, sprintf('subject_%d_backup.mat', subjID));

%% ---- 加载 trial list -------------------------------------------------
hasTrialList = false;
numTrials    = 120;
triallist    = [];

triallistDir  = fullfile(expDir, 'triallist');
triallistFile = fullfile(triallistDir, sprintf('triallist_%d.csv', subjID));

try
    if exist(triallistFile, 'file')
        triallist = readtable(triallistFile);
        numTrials = height(triallist);
        fprintf('Loaded trial list: %s (%d trials)\n', triallistFile, numTrials);
        hasTrialList = true;
    else
        fprintf('No trial list found for subject %d, running %d demo trials.\n', ...
            subjID, numTrials);
    end
catch
    fprintf('readtable failed (Octave?), running %d demo trials.\n', numTrials);
end

%% ---- Data 累加器 -----------------------------------------------------
Data = struct();
Data.trial     = (1:numTrials)';
Data.completed = false(numTrials, 1);
Data.startTime = nan(numTrials, 1);
Data.endTime   = nan(numTrials, 1);

%% ---- 备份恢复 ---------------------------------------------------------
startTrial = 1;
if ~IsOctave && exist(backupFile, 'file')
    choice = questdlg(...
        ['Detected an incomplete previous session for subject ' num2str(subjID) '.'], ...
        'Data Recovery', ...
        'Resume', 'Start Over', 'Resume');
    if strcmp(choice, 'Resume')
        loaded = load(backupFile, 'backupData');
        if isfield(loaded, 'backupData') && isfield(loaded.backupData, 'lastTrial')
            startTrial = loaded.backupData.lastTrial + 1;
            if isfield(loaded.backupData, 'Data')
                Data = loaded.backupData.Data;
            end
            fprintf('Resuming from trial %d (backup loaded).\n', startTrial);
        else
            fprintf('Backup file corrupt, starting fresh.\n');
        end
    else
        fprintf('Starting fresh (backup ignored).\n');
    end
    drawnow;
elseif exist(backupFile, 'file')
    fprintf('Backup found, but skipping GUI recovery (Octave).\n');
end

%% ====================================================================
%%  MAIN EXPERIMENT (try-catch with cleanup)
%% ====================================================================
try

    % ==================================================================
    %  STEP 1 — EDF file name
    % ==================================================================
    edfFile = sprintf('S%d', subjID);
    if length(edfFile) > 8
        edfFile = edfFile(1:8);
    end
    fprintf('EDF file: %s.edf\n', edfFile);

    % ==================================================================
    %  STEP 2 — open Psychtoolbox graphics window
    % ==================================================================
    PsychDefaultSetup(2);
    Screen('Preference', 'SkipSyncTests', 2);
    Screen('Preference', 'VisualDebugLevel', 0);
    Screen('Preference', 'TextAntiAliasing', 0);

    screens = Screen('Screens');
    screenNumber = max(screens);

    [window, wRect] = Screen('OpenWindow', screenNumber, 0, [], 32, 2);
    Screen(window, 'BlendFunction', GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    [winWidth, winHeight] = WindowSize(window);
    [xCenter, yCenter]    = RectCenter(wRect);

    white = WhiteIndex(window);
    black = BlackIndex(window);

    % ==================================================================
    %  STEP 3 — [行为实验准备] 加载材料、显示指导语
    % ==================================================================
    %
    %  用户应在此处完成所有试次前的准备工作:
    %    - 加载刺激纹理 → 存入 h.extra.texMap
    %    - 显示指导语
    %    - 初始化实验数据
    %
    %  关键: 将需要在试次中使用的共享数据存入 h.extra，
    %  这些数据会通过 helpers struct 传递给 runExperimentTrial。
    %
    %  示例:
    %    h.extra.texMap       = functions.loadAllTextures(window, imageDir);
    %    h.extra.subjectInfo  = functions.collectSubjectInfo(subjID);
    %    functions.fillinSubinfo(csvPath, subjID, ...);
    %    h.extra.imageDir     = fullfile(expDir, 'images');
    %    showInstruction(window, h.extra.texMap, 'instruction_start', white, black);

    % ==================================================================
    %  STEP 4 — EyeLink 初始化 (祖传代码模式)
    % ==================================================================
    %
    %  关键: EyelinkInit(dummymode, 1) — 第二个参数=1 表示使用 PTB 集成，
    %  EyeLink 驱动会自动获取屏幕坐标，无需手动设置 screen_pixel_coords。

    el = EyelinkInitDefaults(window);

    el.backgroundcolour         = black;
    el.msgfontcolour            = white;
    el.imgtitlecolour           = white;
    el.calibrationtargetcolour  = white;
    el.targetbeep               = 0;
    el.calibrationtargetsize    = 1;
    el.calibrationtargetwidth   = 0.5;

    el.cal_target_beep                = [600  0.5  0.05];
    el.drift_correction_target_beep   = [600  0.5  0.05];
    el.calibration_failed_beep        = [400  0.5  0.25];
    el.calibration_success_beep       = [800  0.5  0.25];
    el.drift_correction_failed_beep   = [400  0.5  0.25];
    el.drift_correction_success_beep  = [800  0.5  0.25];

    EyelinkUpdateDefaults(el);

    if ~EyelinkInit(dummymode, 1)
        fprintf('Eyelink Init aborted.\n');
        cleanup;
        return;
    end

    [v, vs] = Eyelink('GetTrackerVersion');
    fprintf('Running on ''%s'' tracker.\n', vs);

    % ==================================================================
    %  STEP 5 — 配置 tracker (祖传代码的最小配置)
    % ==================================================================
    %
    %  注意: 以下配置是最小集合，已被 304A 实验室验证可用。
    %  不使用 screen_pixel_coords (由 PTB 集成自动处理)。
    %  不使用 calibration_type / generate_default_targets (使用默认设置)。
    %  saccade_velocity_threshold = 30 (祖传值，非 35)。

    Eyelink('command', 'add_file_preamble_text ''Recorded by eyelink_template_usable''');

    Eyelink('command', 'link_sample_data = LEFT,RIGHT,GAZE,AREA');
    Eyelink('command', 'link_event_data = GAZE,GAZERES,HREF,AREA,VELOCITY');
    Eyelink('command', 'link_event_filter = LEFT,RIGHT,FIXATION,BLINK,SACCADE,BUTTON');
    Eyelink('command', 'file_sample_data  = LEFT,RIGHT,GAZE,HREF,AREA,GAZERES,STATUS,INPUT');
    Eyelink('command', 'file_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');

    Eyelink('command', 'saccade_velocity_threshold = 30');
    Eyelink('command', 'saccade_acceleration_threshold = 9500');

    % ==================================================================
    %  STEP 6 — 打开 EDF + 校准 (祖传代码模式)
    % ==================================================================
    Eyelink('Openfile', edfFile);

    % 进入 EyeLink Camera Setup 模式 (校准 + 验证)
    EyelinkDoTrackerSetup(el);
    KbWait;   % 祖传模式: 校准后手动按键确认

    Eyelink('Message', 'SUBJECT_ID %d', subjID);
    Eyelink('Message', 'EXP_START %s', datestr(now, 'yyyy-mm-dd HH:MM:SS'));

    % ==================================================================
    %  STEP 7 — 试次循环
    % ==================================================================

    % ---- 构建 helpers struct，传递给行为实验函数 ----
    h = struct();
    h.sendMsg         = @sendMsg;
    h.getGazeSample   = @getGazeSample;
    h.checkRecording  = @checkRecording;
    h.hostClear       = @hostClear;
    h.hostBox         = @hostBox;
    h.hostCross       = @hostCross;
    h.doCalibration   = @doCalibration;
    h.dummymode       = dummymode;
    h.extra           = struct();   % 用户自定义数据容器
    h.escKey          = escKey;
    h.spaceKey        = spaceKey;
    h.winWidth        = winWidth;
    h.winHeight       = winHeight;
    h.xCenter         = xCenter;
    h.yCenter         = yCenter;
    h.white           = white;
    h.black           = black;

    for trial = startTrial:numTrials

        % ----- ESC 检查 (试次边界，非阻塞) -----
        [keyDown, ~, keyCode] = KbCheck(-1);
        if keyDown && keyCode(escKey)
            fprintf('ESC pressed — aborting after trial %d.\n', trial - 1);
            sendMsg('EXPERIMENT_ABORTED trial=%d', trial - 1);
            lastCompleted = trial - 1;
            if lastCompleted >= 1
                backupData.lastTrial = lastCompleted;
                backupData.Data = Data;
                backupData.timestamp = datestr(now);
                save(backupFile, 'backupData');
                fprintf('Backup saved (trial %d).\n', lastCompleted);
            end
            break;
        end

        % ----- 试次开始消息 -----
        Eyelink('Message', 'TRIAL ID %d', trial);
        Eyelink('command', 'record_status_message "TRIAL %d / %d"', trial, numTrials);

        % ----- Host PC 屏幕绘制 (祖传模式) -----
        Eyelink('Command', 'clear_screen 0');
        Eyelink('command', 'draw_cross %d %d 15', xCenter, yCenter);

        WaitSecs(0.1);

        % ----- 开始录制 (祖传模式: 直接 StartRecording) -----
        Eyelink('StartRecording');

        eye_used = Eyelink('EyeAvailable');
        if eye_used == el.BINOCULAR
            eye_used = el.LEFT_EYE;
        end

        h.eye_used = eye_used;

        WaitSecs(0.1);

        % ----- 调用行为实验函数 -----
        %
        %  runExperimentTrial 被 StartRecording / StopRecording 包围，
        %  可以在内部自由使用以下方式与 EyeLink 交互:
        %
        %    (A) 直接使用 Eyelink 工具箱:
        %        Eyelink('Message', 'my_event');
        %        evt = Eyelink('NewestFloatSample');
        %
        %    (B) 使用 helpers struct:
        %        h.sendMsg('my_event');
        %        [gx, gy, pa] = h.getGazeSample(eye_used);
        %
        %  两者等效，(B) 提供了额外的容错保护。

        if hasTrialList
            trialData = table2struct(triallist(trial, :));
        else
            trialData = struct();
        end

        try
            trialResult = runExperimentTrial(window, el, trial, trialData, h);
        catch ME
            fprintf('Trial %d error: %s\n', trial, ME.message);
            trialResult = struct();
        end

        % ----- 停止录制 -----
        WaitSecs(0.1);
        Eyelink('Stoprecording');

        Screen('FillRect', window, el.backgroundcolour);
        Screen('Flip', window);
        Eyelink('Message', 'BLANK_SCREEN');

        % ----- 试次结束消息 -----
        WaitSecs(0.001);
        Eyelink('Message', 'END ID %d', trial);
        Eyelink('Message', 'TRIAL_RESULT 0');

        % 传递 trialResult 到 Data (用户在 runExperimentTrial 中设置的字段)
        if ~isempty(trialResult)
            fnames = fieldnames(trialResult);
            for fi = 1:length(fnames)
                fn = fnames{fi};
                if ~isfield(Data, fn)
                    Data.(fn) = cell(numTrials, 1);
                end
                val = trialResult.(fn);
                if iscell(Data.(fn))
                    Data.(fn){trial} = val;
                else
                    Data.(fn)(trial) = val;
                end
            end
        end

        Data.completed(trial) = true;
        Data.startTime(trial)  = GetSecs;
        Data.endTime(trial)    = GetSecs;

        % ----- 自动保存 -----
        if mod(trial, autoSaveInterval) == 0 || trial == numTrials
            backupData.lastTrial = trial;
            backupData.Data = Data;
            backupData.timestamp = datestr(now);
            save(backupFile, 'backupData');
            fprintf('Auto-save at trial %d/%d.\n', trial, numTrials);
        end

        % ----- 间隔 -----
        WaitSecs(0.5);
    end

    % ==================================================================
    %  STEP 8 — 关闭 EDF & 接收文件 (祖传代码模式)
    % ==================================================================
    Eyelink('CloseFile');

    try
        fprintf('Receiving data file ''%s.edf'' ...\n', edfFile);
        status = Eyelink('ReceiveFile');
        if status > 0
            fprintf('ReceiveFile status %d\n', status);
        end
        edfFull = [edfFile '.edf'];
        if exist(edfFull, 'file') == 2
            fprintf('Data file ''%s'' saved to ''%s''.\n', edfFull, pwd);
        else
            fprintf('WARNING: ''%s'' not found after ReceiveFile.\n', edfFull);
        end
    catch rdf
        fprintf('Problem receiving data file ''%s.edf'': %s\n', edfFile, rdf.message);
    end

    % ==================================================================
    %  STEP 9 — 清理
    % ==================================================================
    cleanup;
    fprintf('Experiment finished successfully.\n');

    if exist(backupFile, 'file')
        delete(backupFile);
        fprintf('Backup file deleted (experiment complete).\n');
    end

catch ME

    if exist('trial', 'var')
        lastErr = trial - 1;
    else
        lastErr = 1;
    end
    if lastErr >= 1 && exist('Data', 'var')
        try
            backupData.lastTrial = lastErr;
            backupData.Data = Data;
            backupData.timestamp = datestr(now);
            save(backupFile, 'backupData');
            fprintf('Backup saved at error (trial %d).\n', lastErr);
        catch
            fprintf('WARNING: could not write backup on error.\n');
        end
    end

    cleanup;
    fprintf('%s: error occurred.\n', mfilename);
    psychrethrow(ME);

end

%% ====================================================================
%%  NESTED: EyeLink Helpers (封装，提供容错)
%% ====================================================================

    function cleanup
        try
            Eyelink('Shutdown');
        catch
        end
        try
            Screen('CloseAll');
        catch
        end
        try
            ShowCursor;
        catch
        end
    end

    function sendMsg(formatStr, varargin)
        try
            Eyelink('Message', formatStr, varargin{:});
        catch
        end
    end

    function [gx, gy, pa] = getGazeSample(eye_used)
        %
        % getGazeSample — 轮询最新注视样本 (祖传代码模式)
        %
        % 基于 NewFloatSampleAvailable / NewestFloatSample，
        % 从最新样本中提取注视坐标和瞳孔数据。
        %
        % OUTPUT:
        %   gx, gy — 注视坐标 (pixels)，无有效数据时返回 NaN
        %   pa     — 瞳孔面积/直径，无有效数据时返回 NaN
        %
        gx = NaN;
        gy = NaN;
        pa = NaN;

        if Eyelink('NewFloatSampleAvailable') > 0
            evt = Eyelink('NewestFloatSample');
            if eye_used ~= -1
                x = evt.gx(eye_used + 1);
                y = evt.gy(eye_used + 1);
                p = evt.pa(eye_used + 1);
                if x ~= el.MISSING_DATA && y ~= el.MISSING_DATA && p > 0
                    gx = x;
                    gy = y;
                    pa = p;
                end
            end
        end
    end

    function errorVal = checkRecording()
        errorVal = Eyelink('CheckRecording');
    end

    function hostClear()
        Eyelink('Command', 'clear_screen 0');
    end

    function hostBox(rect)
        %
        % hostBox — 在 Host PC 屏幕上绘制矩形框 (祖传代码模式)
        %
        % rect = [left, top, right, bottom] in pixels
        %
        Eyelink('Command', 'draw_box %d %d %d %d 15', ...
            round(rect(1)), round(rect(2)), round(rect(3)), round(rect(4)));
    end

    function hostCross(x, y)
        %
        % hostCross — 在 Host PC 屏幕上绘制十字
        %
        Eyelink('command', 'draw_cross %d %d 15', round(x), round(y));
    end

    function doCalibration()
        %
        % doCalibration — 重新校准 (祖传代码模式)
        %
        % 调用 EyelinkDoTrackerSetup 进入校准+验证模式，
        % 随后 KbWait 等待主试确认。
        %
        EyelinkDoTrackerSetup(el);
        KbWait;
    end

%% ====================================================================
%%  NESTED: runExperimentTrial — 行为实验占位函数
%% ====================================================================
%%
%%  用户应替换此函数的内部实现以实现自己的实验逻辑。
%%
%%  此占位函数演示了完整的试次流程:
%%    Phase 1: 呈现注视点 + 漂移校正标记 (0.5s)
%%    Phase 2: 注视点保持检查 (注视条件: 注视点中心, 500ms)
%%    Phase 3: 搜索/决策画面
%%    Phase 4: 按键反应收集
%%    Phase 5: 反馈 / 空屏
%%
%%  所有 EyeLink 操作都可以通过 h.xxx helpers 或直接调用 Eyelink 完成。
%%
%%  返回值 trialResult 是一个 struct，其字段会被自动合并到主循环的 Data 中。

    function trialResult = runExperimentTrial(window, el, trial, trialData, h)
        %
        % runExperimentTrial — 单试次行为实验 (占位函数)
        %
        % INPUT:
        %   window    — PTB 窗口句柄
        %   el        — EyeLink 默认设置
        %   trial     — 当前试次号 (1-based)
        %   trialData — 当前试次的条件数据 (struct)
        %   h         — helpers struct (sendMsg, getGazeSample, ...)
        %
        % OUTPUT:
        %   trialResult — struct，可以包含任意字段，如:
        %     .rt        — 反应时 (s)
        %     .choice    — 选择 (1/2/...)
        %     .accuracy  — 正确性 (0/1)
        %
        % 注意: 此函数被 StartRecording/StopRecording 包围，
        %  可以安全地调用 Eyelink('Message', ...) 或其他 EyeLink 函数。
        %

        trialResult = struct();
        trialResult.rt       = NaN;
        trialResult.choice   = 0;
        trialResult.accuracy = NaN;

        % ---- Phase 1: 注视点呈现 ----
        h.sendMsg('FIXATION_START');

        Screen('FillRect', window, h.black);
        Screen('DrawText', window, '+', h.xCenter - 15, h.yCenter - 15, h.white);
        Screen('Flip', window);
        % 同步时间标记 (可选)
        % Eyelink('Message', 'SYNCTIME');

        WaitSecs(0.5);

        h.sendMsg('FIXATION_END');

        % ---- Phase 2: 注视点保持检查 (可选, 祖传代码模式) ----
        %
        %  以下代码演示了如何使用 getGazeSample 进行在线注视点轮询。
        %  如果你的实验不需要注视条件控制，删除此段即可。
        %
        %  注视条件: 在 fixRadius 像素范围内保持 fixDuration 秒

        needFixCheck = false;   % 设为 true 启用注视点检查

        if needFixCheck && ~h.dummymode
            fixDuration = 0.5;
            fixRadius   = 100;   % pixels
            ncount = 1;
            TimeMat = NaN(1, 10000);

            h.sendMsg('FIXCHECK_START');

            while true
                err = h.checkRecording();
                if err ~= 0
                    break;
                end

                [gx, gy] = h.getGazeSample(h.eye_used);

                if ~isnan(gx) && ~isnan(gy)
                    dist = sqrt((gx - h.xCenter)^2 + (gy - h.yCenter)^2);
                    if dist <= fixRadius
                        TimeMat(ncount) = GetSecs;
                        if (TimeMat(ncount) - TimeMat(1)) > fixDuration
                            h.sendMsg('FIXCHECK_PASS');
                            break;
                        end
                        ncount = ncount + 1;
                    else
                        ncount = 1;
                    end
                end

                % ESC 中止
                [kd, ~, kc] = KbCheck(-1);
                if kd && kc(h.escKey)
                    error('ESC pressed during fixation check');
                end

                % 可选: P 键重新校准
                if kd && kc(KbName('P'))
                    h.doCalibration();
                    break;
                end

                WaitSecs(0.001);
            end
        end

        % ---- Phase 3: 呈现刺激 ----
        h.sendMsg('STIMULUS_START');

        % 可以通过 h.extra.texMap 获取纹理:
        % texLeft = h.extra.texMap('low_1_grey');

        Screen('FillRect', window, h.black);
        Screen('DrawText', window, ...
            sprintf('Trial %d\n\n[ runExperimentTrial placeholder ]\n\nh.extra fields: %s\n\nPress SPACE to respond', ...
                trial, strjoin(fieldnames(h.extra), ', ')), ...
            h.xCenter - 250, h.yCenter - 60, h.white);
        Screen('Flip', window);
        Eyelink('Message', 'SYNCTIME');

        % ---- Phase 4: 收集反应 ----
        h.sendMsg('RESPONSE_WAIT');

        tStart = GetSecs;
        while true
            err = h.checkRecording();
            if err ~= 0
                break;
            end

            [kd, ~, kc] = KbCheck(-1);
            if kd && kc(h.escKey)
                h.sendMsg('ESC_PRESSED trial=%d', trial);
                error('ESC pressed during response');
            end
            if kd && kc(h.spaceKey)
                h.sendMsg('RESPONSE trial=%d key=SPACE', trial);
                trialResult.choice = 1;
                break;
            end

            WaitSecs(0.005);
        end

        trialResult.rt = GetSecs - tStart;

        h.sendMsg('RESPONSE_END RT=%.3f', trialResult.rt);

        % ---- Phase 5: 反馈 / 空白 ----
        Screen('FillRect', window, h.black);
        DrawFormattedText(window, ...
            sprintf('Response: %.0f ms', trialResult.rt * 1000), ...
            'center', h.yCenter - 20, h.white);
        Screen('Flip', window);

        WaitSecs(0.3);

        h.sendMsg('TRIAL_END');
    end

end
