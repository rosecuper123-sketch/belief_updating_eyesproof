% experiment1_A_autorun.m
% Auto-run version for dummy-mode full-flow testing
% Based on experiment1_A.m with auto-advance through all interactive screens
% Follows debugMP.md principles: auto-mode skips human interaction, uses WaitSecs
%
% Usage: Run directly in MATLAB. All interactive steps auto-advance.
%        To revert to manual mode, run experiment1_A.m instead.

clear; clc; sca;

fprintf('========================================\n');
fprintf('  exp_ver4 Dummy Mode Auto-Run Test\n');
fprintf('  Start: %s\n', datestr(now));
fprintf('========================================\n');

testMode = true;

Screen('Preference', 'SkipSyncTests', 1);  % 测试模式跳过同步检测以加速
Screen('Preference', 'TextEncodingLocale', 'UTF-8');

try
    textColor = [0 0 0];
    textSize = 45;
    prob1 = 70;
    prob2 = 30;
    prob3 = 60;
    text1 = sprintf('%d%%', prob1);
    text2 = sprintf('%d%%', prob2);
    text3 = sprintf('%d%%', prob3);

    dummymode = 1;

    round1 = 40;
    round2 = 40;

    % Auto-fill subject info
    data = {'999', '1', '25', '2'};
    fprintf('[AUTO] Subject: ID=%s, Gender=%s, Age=%s, Hand=%s\n', data{:});

    % Validate subject ID
    if isempty(data{1}) || ~isfinite(str2double(data{1}))
        error('Subject ID is empty');
    end

    % Pre-initialize estimation struct with mock data
    estimation = struct();
    estimation.point1 = 50;  estimation.range1 = [25 75];
    estimation.point2 = 50;  estimation.range2 = [25 75];
    estimation.point3 = 50;  estimation.range3 = [25 75];
    estimation.point4 = 50;  estimation.range4 = [25 75];

    % Load images
    imageFiles = {'1.3.png', '2.3.png', '3.3.png', '4.3.png', '5.3.png', '6.3.png'};
    imgRGBA_0 = cell(6, 1);
    for k = 1:6
        [imgRGB, ~, alpha] = imread(imageFiles{k});
        if isempty(alpha)
            alpha = uint8(ones(size(imgRGB, 1), size(imgRGB, 2)) * 255);
        end
        imgRGBA_0{k} = cat(3, imgRGB, alpha);
    end
    fprintf('[AUTO] Images loaded: 6/6\n');

    % Open PTB window
    [window, Rect] = PsychImaging('OpenWindow', 0, [128 128 128]);
    KbName('UnifyKeyNames');
    Screen('TextFont', window, 'Simsun');

    % ======== EyeLink Init ========
    el = EyelinkInitDefaults(window);
    el.backgroundcolour         = [0 0 0];
    el.foregroundcolour         = [0 0 0];
    el.msgfontcolour            = [255 255 255];
    el.imgtitlecolour           = [255 255 255];
    el.calibrationtargetcolour  = [255 255 255];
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

    if EyelinkInit(dummymode, 1) ~= 0
        Eyelink('Command', 'sample_rate = 1000');
        Eyelink('Command', 'file_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');
        Eyelink('Command', 'file_sample_data  = LEFT,RIGHT,GAZE,HREF,AREA,GAZERES,STATUS,INPUT');
        Eyelink('Command', 'link_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');
        Eyelink('Command', 'link_sample_data  = LEFT,RIGHT,GAZE,GAZERES,AREA,STATUS,INPUT');
        Eyelink('Command', 'recording_parse_type = GAZE');
        Eyelink('Command', 'heuristic_filter = 1');

        edfFile = sprintf('S%02d.edf', str2double(data{1}));
        Eyelink('Openfile', edfFile);
        fprintf('[AUTO] EDF opened: %s\n', edfFile);
    else
        sca;
        error('Eyelink Init failed');
    end

    HideCursor;

    [screenX, screenY] = Screen('WindowSize', window);
    [xcenter, ycenter] = WindowCenter(window);

    textSize = 45;
    fixeyelength = round(screenY * 0.12);
    fixation_duration_threshold = 0.5;

    P_key = KbName('P');

    % ======== Welcome Screen (auto-advance) ========
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('欢迎参与本次抽奖投注游戏！'), 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('你将扮演一位抽奖机玩家进行多轮游戏'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('[AUTO MODE] 自动运行中，请勿操作'), 'center', Rect(4) * 0.55, textColor);
    Screen('Flip', window);
    fprintf('[AUTO] Welcome screen displayed\n');
    WaitSecs(1.5);

    % ======== Machine Selection Round 1 ========
    fprintf('[AUTO] Skipping choosename, using mock selection: machine 1\n');
    selectedButton1 = 1;
    namesleft = [];

    % ======== Pre-test Estimation Round 1 (skip, use mock) ========
    fprintf('[AUTO] Pre-test estimation round 1: using mock data (point=50, range=[25 75])\n');
    % Estimation data already initialized in struct

    % ======== Rules Screen (auto-advance) ========
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('游戏规则：'), 'center', Rect(4) * 0.3, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为中奖，你投入的代币将翻倍返还'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('[AUTO MODE] 即将自动开始'), 'center', Rect(4) * 0.55, textColor);
    Screen('Flip', window);
    WaitSecs(1.0);

    % ======== Calibration Round 1 ========
    fprintf('[AUTO] Entering calibration round 1...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);
    EyelinkDoTrackerSetup(el);
    while KbCheck; end
    WaitSecs(0.3);
    fprintf('[AUTO] Calibration round 1 done\n');

    % ======== Round 1 Recording ========
    Eyelink('StartRecording');
    WaitSecs(0.1);
    fprintf('[AUTO] Round 1 recording started\n');

    % 20 no-feedback trials (mock)
    fprintf('[AUTO] Mocking noresponse round 1 (20 trials)...\n');
    nores1 = [randi([0 1], 20, 1), 0.4 + rand(20,1)*0.2];

    % 60 feedback trials (mock)
    fprintf('[AUTO] Mocking response round 1 (%d trials)...\n', round1);
    numOnes1 = round(0.2 * prob1);
    nFull1 = floor(round1 / 20); nRem1 = mod(round1, 20);
    opp1 = zeros(1, round1); idx = 1;
    for bi = 1:nFull1
        blk = [ones(1,numOnes1) zeros(1,20-numOnes1)]; blk = blk(randperm(20));
        opp1(idx:idx+19) = blk; idx = idx + 20;
    end
    if nRem1 > 0
        pw = max(0, round(numOnes1/20*nRem1));
        blk = [ones(1,pw) zeros(1,nRem1-pw)]; blk = blk(randperm(nRem1));
        opp1(idx:idx+nRem1-1) = blk;
    end
    haveres1 = zeros(round1, 4); totalScore1 = 100;
    for mi = 1:round1
        bet = randi([0 1]); haveres1(mi,1)=bet; haveres1(mi,2)=0.4+rand*0.2;
        oc = opp1(mi); haveres1(mi,3)=oc;
        if bet==1&&oc==1, s=1; elseif bet==1&&oc==0, s=-1; else s=0; end
        haveres1(mi,4)=s; totalScore1=totalScore1+s;
    end

    Eyelink('StopRecording');
    WaitSecs(0.1);
    fprintf('[AUTO] Round 1 recording stopped. Score=%d\n', totalScore1);

    % ======== Post-test Estimation Round 1 (skip) ========
    fprintf('[AUTO] Post-test estimation round 1: using mock data\n');

    % ======== Transition Screen ========
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('你已经完成1组游戏！'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('[AUTO MODE] 即将进入第二轮'), 'center', Rect(4) * 0.55, textColor);
    Screen('Flip', window);
    WaitSecs(1.0);

    % ======== Machine Selection Round 2 ========
    fprintf('[AUTO] Skipping choosename, using mock selection: machine 2\n');
    selectedButton2 = 2;
    namesleft = [];

    % ======== Pre-test Estimation Round 2 (skip) ========
    fprintf('[AUTO] Pre-test estimation round 2: using mock data\n');

    % ======== Rules Screen Round 2 ========
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('游戏规则：'), 'center', Rect(4) * 0.3, textColor);
    DrawFormattedText(window, double('[AUTO MODE] 即将自动开始第二轮'), 'center', Rect(4) * 0.55, textColor);
    Screen('Flip', window);
    WaitSecs(1.0);

    % ======== Calibration Round 2 ========
    fprintf('[AUTO] Entering calibration round 2...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);
    EyelinkDoTrackerSetup(el);
    while KbCheck; end
    WaitSecs(0.3);
    fprintf('[AUTO] Calibration round 2 done\n');

    % ======== Round 2 Recording ========
    Eyelink('StartRecording');
    WaitSecs(0.1);
    fprintf('[AUTO] Round 2 recording started\n');

    % 20 no-feedback trials (mock)
    fprintf('[AUTO] Mocking noresponse round 2 (20 trials)...\n');
    nores2 = [randi([0 1], 20, 1), 0.4 + rand(20,1)*0.2];

    % 100 feedback trials (mock)
    fprintf('[AUTO] Mocking response round 2 (%d trials)...\n', round2);
    numOnes2 = round(0.2 * prob3);
    nFull2 = floor(round2 / 20); nRem2 = mod(round2, 20);
    opp2 = zeros(1, round2); idx = 1;
    for bi = 1:nFull2
        blk = [ones(1,numOnes2) zeros(1,20-numOnes2)]; blk = blk(randperm(20));
        opp2(idx:idx+19) = blk; idx = idx + 20;
    end
    if nRem2 > 0
        pw = max(0, round(numOnes2/20*nRem2));
        blk = [ones(1,pw) zeros(1,nRem2-pw)]; blk = blk(randperm(nRem2));
        opp2(idx:idx+nRem2-1) = blk;
    end
    haveres2 = zeros(round2, 4); totalScore2 = 100;
    for mi = 1:round2
        bet = randi([0 1]); haveres2(mi,1)=bet; haveres2(mi,2)=0.4+rand*0.2;
        oc = opp2(mi); haveres2(mi,3)=oc;
        if bet==1&&oc==1, s=1; elseif bet==1&&oc==0, s=-1; else s=0; end
        haveres2(mi,4)=s; totalScore2=totalScore2+s;
    end

    Eyelink('StopRecording');
    WaitSecs(0.1);
    fprintf('[AUTO] Round 2 recording stopped. Score=%d\n', totalScore2);

    % ======== Post-test Estimation Round 2 (skip) ========
    fprintf('[AUTO] Post-test estimation round 2: using mock data\n');

    % ======== End Screen ========
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('实验结束'), 'center', Rect(4) * 0.3, [0 0 0]);
    DrawFormattedText(window, double('[AUTO MODE] 测试完成'), 'center', Rect(4) * 0.4, [0 0 0]);
    Screen('Flip', window);
    WaitSecs(1.5);

    % ======== EyeLink Close & Data Transfer ========
    fprintf('[AUTO] Closing EDF...\n');
    Eyelink('CloseFile');
    WaitSecs(2);

    maxRetries = 3;
    transferSuccess = false;
    for retry = 1:maxRetries
        status = Eyelink('ReceiveFile', edfFile, pwd, 0);
        if status ~= -1 && status ~= 0
            transferSuccess = true;
            fprintf('[AUTO] EDF transfer success: %s\n', edfFile);
            break;
        else
            fprintf('[AUTO] EDF transfer retry %d/%d...\n', retry, maxRetries);
            WaitSecs(2);
        end
    end

    if ~transferSuccess
        warning('[AUTO] EDF transfer may have failed, check %s', edfFile);
        Eyelink('ReceiveFile', edfFile, pwd, 1);
    end

    WaitSecs(0.5);
    Eyelink('ShutDown');

    sca;
    Priority(0);
    subjectNumber = data{1};
    gender = data{2};
    age = data{3};
    handedness = data{4};
    datafile = ['EXp_sub' subjectNumber '_' gender '_' age '_' handedness];
    path = pwd;
    if ~exist(fullfile(path, 'data'), 'dir')
        mkdir(fullfile(path, 'data'));
    end
    save(fullfile(path, 'data', [datafile '.mat']), "estimation", "nores1", "haveres1", "totalScore1", "nores2", "haveres2", "totalScore2");

    fprintf('========================================\n');
    fprintf('  AUTO-RUN COMPLETE SUCCESSFULLY\n');
    fprintf('  End: %s\n', datestr(now));
    fprintf('  Data saved: %s\n', fullfile(path, 'data', [datafile '.mat']));
    fprintf('========================================\n');

catch ME
    fprintf('\n========================================\n');
    fprintf('  AUTO-RUN FAILED\n');
    fprintf('  Error: %s\n', ME.message);
    fprintf('  Stack:\n');
    for s = 1:length(ME.stack)
        fprintf('    %s:%d\n', ME.stack(s).name, ME.stack(s).line);
    end
    fprintf('========================================\n');
    try
        if Eyelink('IsConnected')
            fprintf('[AUTO] Attempting emergency EDF rescue...\n');
            Eyelink('CloseFile');
            WaitSecs(2);
            for retry = 1:3
                status = Eyelink('ReceiveFile', edfFile, pwd, 0);
                if status ~= -1 && status ~= 0
                    fprintf('[AUTO] EDF rescued successfully\n');
                    break;
                end
                WaitSecs(2);
            end
        end
    catch
    end
    Eyelink('ShutDown');
    sca;
    psychrethrow(psychlasterror);
    rethrow(ME);
end
