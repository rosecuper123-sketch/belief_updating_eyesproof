  
clear;
clc;
sca;

% 初始化
Screen('Preference'   ...
    , 'SkipSyncTests', 0);
test = 1;

%fprintf('PTB版本: %s\n', Screen('Version'));

try

    % 设置初始参数
    textColor = [0 0 0];%黑色
    textSize= 40;
    prob1 = 70 ; 
    prob2 = 30 ; 
    prob3 = 60 ; 
    text1 = sprintf('%d%%', prob1); 

    text2 = sprintf('%d%%', prob2);
    text3 = sprintf('%d%%', prob3);   

    % 眼动模式开关（0=真实EyeLink, 1=本地调试, 正式实验必须为0）
    dummymode = 0;
    behaviorOnlyStart = false; % emergency: true bypasses ALL EyeLink initialization, preserves real task
    dbg = debugV3('get');

    if dummymode == 1
        answer = questdlg('当前为模拟模式(dummymode=1)，不会记录真实眼动数据！', ...
            '警告', '继续模拟', '终止程序', '终止程序');
        if strcmp(answer, '终止程序') || isempty(answer)
            sca;
            error('用户终止：模拟模式');
        end
    end




    % 获取被试信息
    prompt = {'Subject Number','Gender[1 = m, 2 = f]','Age','Handeness[1 = left, 2 = right]'};
    title = 'Exp infor'; % The title of the dialog box
    definput = {'','','',''}; % Default input value(s)
    % Using inputdlg() to obtain information and save it to cell array
    if dbg.active
        data = {'0','0','0','0'}; % test operator, no participant metadata
    else
        data = inputdlg(prompt,title,[1, 50],definput)';
    end

    % ======== 输入校验：被试编号为空则终止 ========
    if isempty(data) || isempty(data{1}) || ~isfinite(str2double(data{1}))
        uiwait(errordlg('错误：被试编号不能为空，程序已终止'));
        sca;
        error('被试编号为空，程序终止');
    end
    % ===============================================

% ==========================================
    % 统一读取带数字编号的眼动线框老虎机图片
    % ==========================================
    % 使用元胞数组精准定义你要求的文件名
    assert(~isempty(regexp(data{1},'^[0-9]{1,7}$','once')),'Use 1-7 digits for subject number');
    subject = str2double(data{1});
    assert(subject>=0 && subject==floor(subject) && subject<1e7);
    root = fullfile(pwd,'v3_local');
    if dummymode, root=fullfile(root,'simulation'); end
    if ~dbg.active
    assert(~exist(fullfile(pwd,'eyedata',sprintf('S%02d.edf',subject)),'file'),'EDF already exists');
    assert(isempty(dir(fullfile(pwd,'behavdata',['EXp_sub' data{1} '_*.mat']))),'Behavior file already exists');
    end
    if dbg.active
        root=dbg.session;
        plan=debugV3('plan', buildPlanV3(root,subject,dbg.seeds));
        eyeDataDir=root; behavDataDir=root;
    else
        % Keep the shared plan registry for duplicate checks, isolate trial files.
        sessionDir=fullfile(root,sprintf('S%02d',subject));
        assert(~exist(sessionDir,'dir'),'Subject session already exists');
        plan = buildPlanV3(root,subject);
        root=sessionDir;
        assert(mkdir(root),'Cannot create subject directory');
        cfg=struct('active',false,'session',root,'profile','formal','sizeMode','full', ...
            'edfName',sprintf('S%02d.edf',subject),'fontName','Simsun');
        save(fullfile(root,'debug_config.mat'),'cfg');
        debugV3('formal',cfg);
        fprintf('Formal session: %s\n',root);
    end
    plan.root = root;
    plan.simulated=logical(dummymode);
    plan.acquisitionVersion='3.4.1';
    save(fullfile(root,'plan.mat'),'plan');
    eyeV34('init',root);
    atomicV34(fullfile(root,'participant.mat'),struct('subjectInput',{data}));
    round1=plan.counts(2);
    round2=plan.counts(4);
    imageFiles = {'1.3.png', '2.3.png', '3.3.png', '4.3.png', '5.3.png','6.3.png'};
     
    imgRGBA_0 = cell(6, 1);
    for k = 1:6
        % 直接读取 PNG 图片及自带的 Alpha 透明通道
        [imgRGB, ~, alpha] = imread(imageFiles{k});
        
        if isempty(alpha)
            % 如果图片不幸没有 Alpha 通道，默认全不透明
            alpha = uint8(ones(size(imgRGB, 1), size(imgRGB, 2)) * 255);
        end
        % 组合为带有透明度的 RGBA 矩阵，供后续子函数直接使用
        imgRGBA_0{k} = cat(3, imgRGB, alpha);
    end

    % 创建PTB窗口（中性灰背景，恒定亮度）
    [window, Rect] = PsychImaging('OpenWindow', 0, [128 128 128]); % 灰色背景
    KbName('UnifyKeyNames'); % 使键盘名称统一跨不同操作系统
    if dbg.active
        Screen('TextFont',window,dbg.fontName);
        debugV3('meta',sprintf('requested=%s resolved=%s renderer=%g',dbg.fontName,Screen('TextFont',window),Screen('Preference','TextRenderer')));
    else
        Screen('TextFont',window,'Simsun');
    end
    
    % ======== EyeLink 初始化（解决校准闪退） ========
    el=struct(); % remains harmless in behavior-only mode
    edfFile = sprintf('S%02d.edf', str2double(data{1}));
    if dbg.active, edfFile=dbg.edfName; end
    if length(edfFile) > 12
        error('EDF文件名过长(不含后缀超8个字符): %s', edfFile);
    end
    atomicV34(fullfile(root,'edf_identity.mat'),struct('edfFile',edfFile));
    if behaviorOnlyStart || plan.simulated
        eyeBehaviorV34();
    else
    try
    eyeV34('note','NATIVE_BEGIN EyelinkInitDefaults');
    el = EyelinkInitDefaults(window);
    eyeV34('note','NATIVE_END EyelinkInitDefaults');
    el.backgroundcolour = [128 128 128];
    el.foregroundcolour = [0 0 0];
    el.msgfontcolour    = [0 0 0];
    el.targetbeep = 0;
    el.calibrationtargetsize = 2.5;
    el.calibrationtargetwidth = 1;
    eyeV34('note','NATIVE_BEGIN EyelinkUpdateDefaults');
    EyelinkUpdateDefaults(el);
    eyeV34('note','NATIVE_END EyelinkUpdateDefaults');
    
        eyeV34('note','NATIVE_BEGIN EyelinkInit');
        if EyelinkInit(dummymode, 1) ~= 1, error('EyeV34:Init','EyeLink initialization failed'); end
        eyeV34('note','NATIVE_END EyelinkInit');
        debugV3('command', 'sample_rate = 1000');
    debugV3('command', 'file_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');
    debugV3('command', 'file_sample_data  = LEFT,RIGHT,GAZE,HREF,AREA,GAZERES,STATUS,INPUT,PUPIL');
    debugV3('command', 'link_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');
    debugV3('command', 'link_sample_data  = LEFT,RIGHT,GAZE,GAZERES,AREA,STATUS,INPUT,PUPIL');
    debugV3('command', 'recording_parse_type = GAZE');
    debugV3('command', 'heuristic_filter = 1');
        coordsStatus=eyeV34('call','Command','screen_pixel_coords = 0 0 %d %d',round(Rect(3)-1),round(Rect(4)-1));
        if coordsStatus~=0, error('EyeV34:Coords','Screen coordinate setup failed'); end
        openStatus = eyeV34('call','OpenFile', edfFile);
        if openStatus ~= 0, error('EyeV34:Open','EyeLink EDF open failed (%d)',openStatus); end
        eyeV34('opened',true);
        eyeV34('call','Message',sprintf('DISPLAY_COORDS 0 0 %d %d',round(Rect(3)-1),round(Rect(4)-1)));
    catch EYE_INIT
        eyeV34('fault',['Initialization: ' EYE_INIT.message]);
        eyeRecoveryV34(window,el,'EyeLink initialization failed (no EDF reopened)');
    end
    end % behaviorOnlyStart/simulation bypass
    % ================================
    
    HideCursor;

    [screenX, screenY] = Screen('WindowSize', window);
    [xcenter, ycenter] = WindowCenter(window);

    frameInterval=Screen('GetFlipInterval',window);
    debugV3('meta',sprintf('screen=%dx%d; IFI=%.9f s; MATLAB=%s; computer=%s',screenX,screenY,frameInterval,version,computer));
    save(fullfile(root,'display.mat'),'screenX','screenY','Rect','frameInterval');
    textSize = 45;     % 1080p 优化
    
    fixeyelength = round(screenY * 0.12);    % 中央注视区直径（~12%屏高 ≈ 2.6°视角，放宽以兼容校准偏差）
    fixation_duration_threshold = plan.hold;
    
    P_key = KbName('P');
    xStart = screenX * 0.2;
    xEnd = screenX * 0.8;
    yPosition = screenY * 0.5;

    confirmButtonX = 4 * Rect(3) / 5;
    confirmButtonY = Rect(4) / 3;
    confirmButtonWidth = 300;
    confirmButtonHeight = 150;
    buttonWidth = 300;
    buttonHeight = 150;
    Screen('TextSize', window, textSize);

    HideCursor;
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('欢迎参与本次抽奖投注游戏！'), 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('你将扮演一位抽奖机玩家进行多轮游戏'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('你的目的是利用有限的抽奖机互动机会获取尽可能多的代币'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('你需要在每轮游戏前选择一个未知概率的抽奖机，并根据指导进行投注与抽奖'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4) * 0.75, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'welcome');
    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                sca;
                error('Experiment:UserAbort','ESC');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end

    [namesleft,selectedButton1] = choosename(window, Rect, textSize, textColor, prob1,1,0,imgRGBA_0, el, P_key);
    
    %% 前测
    positions = [0.25 0.5 0.75];
    labels = {'25%', '50%', '75%'};
    isRunning = true;
    isEstimatingRange = false;
    click1 = false;
    click2 = false;
    selectedPoint1 = [];
    selectedPoint2 = [];
    point1 = [];
    range1 = [];

    while isRunning
        dbgRange=isEstimatingRange; dbgClick1=click1; dbgClick2=click2;
        drawAxis(window, xStart, xEnd, yPosition, positions, labels, textSize);

        Screen('TextSize', window, textSize);
        ShowCursor('Arrow',window);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请估计该抽奖机的实际中奖概率'), 'center', yPosition - 200, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计实际中奖概率的80%概率区间'), 'center', yPosition - 200, [0 0 0]);
        end

        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range1 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range1 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range1 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        [x, y, buttons] = GetMouse();
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            error('Experiment:UserAbort', 'Experiment terminated by ESC during estimation');
        end
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                click1 = true;
                selectedPoint1 = [x, y];
                waitForMouseRelease(window);
                estimation.point1 = calcPercent(x, xStart, xEnd);
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
            else
                click2 = true;
                selectedPoint2 = [x, y];
                waitForMouseRelease(window);
            end
        end

        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
                waitForMouseRelease(window);
            elseif isEstimatingRange && click2
                isRunning = false;
                waitForMouseRelease(window);
            end
        end

        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight, textSize);
        end
        Screen('TextSize', window, 35);
        DrawFormattedText(window,double('你选择抽奖机的标注中奖概率为:'),  Rect(3) *0.05, Rect(4)*0.1, textColor);
        Screen('TextStyle', window, 1);
        Screen('TextSize', window, 55);
        DrawFormattedText(window, double(text1),  Rect(3)*0.1, Rect(4)*0.20, textColor);
        Screen('TextStyle', window, 0);
        Screen('TextSize', window, textSize);
        Screen('Flip', window);
        debugV3('capture',window,sprintf('r1_pre_range%d_point%d_bound%d',dbgRange,dbgClick1,dbgClick2));
        WaitSecs(0.01);
    end

    %% 过渡
    HideCursor;
    Screen('TextStyle', window, 0);
    Screen('TextSize', window, textSize);
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('开始游戏前，请先认真查看游戏规则：') , 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为中奖，你投入的代币将翻倍返还'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为未中奖，你将消耗一枚代币'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('若你在本次互动中不投币，你的代币总数不会发生改变'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('你的游戏本金为100枚代币'), 'center', Rect(4) * 0.65, textColor);
    DrawFormattedText(window, double('你需要尽可能获得更多代币'), 'center', Rect(4) * 0.75, textColor);
    DrawFormattedText(window, double('按空格键开始游玩'), 'center', Rect(4) * 0.90, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round1_transition');

    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                sca;
                error('Experiment:UserAbort','ESC');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end

    HideCursor;
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('接下来将进入投注游戏'), 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('为了保证我们的眼部记录设备能精准工作，请你协助配合以下几点要求：'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('请将下巴舒适地靠在托架上，额头贴紧前托'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('在实验开始后，请尽量保持头部和身体不动，避免大幅度晃动'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('你可以像日常使用电脑时一样自然地转动眼球并眨眼'), 'center', Rect(4) * 0.65, textColor);
    DrawFormattedText(window, double('两轮游戏之间设有休息时间，眼睛疲劳时可在休息时放松'), 'center', Rect(4) * 0.73, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4) * 0.85, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round1_rules_1');
    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                error('Experiment:UserAbort', '实验被用户按 ESC 终止');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end
    
    HideCursor;
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('在进入游戏前将进行眼部校准环节'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('屏幕上会依次出现若干个圆点，请用你的眼睛紧跟圆点的移动'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('当圆点静止时，请盯住圆点的中心，直到它消失或移动'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('准备好后请按空格键进入校正程序'), 'center', Rect(4) * 0.75, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round1_rules_2');
    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                error('Experiment:UserAbort', '实验被用户按 ESC 终止');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end
    
    
    
    % ======== 第一轮眼动校准（第一组无反馈阶段开始前） ========
    % 先清屏，避免残留旧画面干扰校准
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);
    safeSetupV34(window,el);
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);  % Display PC Reclaim (P0)
    % ==========================================================

    [nores1, log1] = noresponse(window, Rect, prob1, selectedButton1, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, plan.starts(1), 1, 'NORES', plan.counts(1), plan);
    recoverV34(root);
 
    [haveres1, totalScore1, log2] = response(window, Rect, prob1, round1, prob1, selectedButton1, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, plan.starts(2), 2, 'RES', plan);
    recoverV34(root);
   
    
    %% 后测
    positions = [0.25 0.5 0.75];
    labels = {'25%', '50%', '75%'};
    isRunning = true;
    isEstimatingRange = false;
    click1 = false;
    click2 = false;
    selectedPoint1 = [];
    selectedPoint2 = [];
    point2 = [];
    range2 = [];

    while isRunning
        dbgRange=isEstimatingRange; dbgClick1=click1; dbgClick2=click2;
        drawAxis(window, xStart, xEnd, yPosition, positions, labels, textSize);
        ShowCursor('Arrow',window);
        Screen('TextSize', window, textSize);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请再次估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);
        end

        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range2 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range2 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range2 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        [x, y, buttons] = GetMouse();
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            error('Experiment:UserAbort', 'Experiment terminated by ESC during estimation');
        end
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                click1 = true;
                selectedPoint1 = [x, y];
                waitForMouseRelease(window);
                estimation.point2 = calcPercent(x, xStart, xEnd);
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
            else
                click2 = true;
                selectedPoint2 = [x, y];
                waitForMouseRelease(window);
            end
        end

        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
                waitForMouseRelease(window);
            elseif isEstimatingRange && click2
                isRunning = false;
                waitForMouseRelease(window);
            end
        end

        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight, textSize);
        end
        label_fontsize = 35;
        label_x = Rect(3)*0.02;
        label_y = 90;
        Screen('TextSize', window, label_fontsize);
        DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
        Screen('TextSize', window, textSize);
        trial_wid = 150;
        trial_hei = 179;                  % round(150 * 4620 / 3864) 预计算
        trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];
        PicTexture = Screen('MakeTexture', window, imgRGBA_0{selectedButton1});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, PicTexture, [], trial_pos);
        Screen('Close', PicTexture);
        Screen('Flip', window);
        debugV3('capture',window,sprintf('r1_post_range%d_point%d_bound%d',dbgRange,dbgClick1,dbgClick2));
        WaitSecs(0.01);
    end
    
    showTimedBreakAndContinue(window, Rect, textColor, textSize, 90, ...
        {'本轮投注游戏结束，请休息90秒', '你可以喝水、眨眼或活动眼球', '休息期间请尽量不要查看手机'}, ...
        {'休息时间结束', '请重新将下巴和额头放稳', '准备好后按空格键进入下一步'});
    
    
    HideCursor;

    %% 第二次实验
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('你已经完成1组游戏！') , 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('接下来将更换抽奖机再次进行投注游戏'), 'center', Rect(4) * 0.4, textColor);
    DrawFormattedText(window, double('你需要重新选择一台抽奖机，并根据指导完成游戏'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4) * 0.55, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round2_transition');
    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end

    [namesleft,selectedButton2] = choosename(window, Rect,textSize, textColor, prob2,2,selectedButton1,imgRGBA_0, el, P_key);

    %% 前测（第二轮）
    positions = [0.25 0.5 0.75];
    labels = {'25%', '50%', '75%'};
    isRunning = true;
    isEstimatingRange = false;
    click1 = false;
    click2 = false;
    selectedPoint1 = [];
    selectedPoint2 = [];
    point1 = [];
    range1 = [];

    while isRunning
        dbgRange=isEstimatingRange; dbgClick1=click1; dbgClick2=click2;
        drawAxis(window, xStart, xEnd, yPosition, positions, labels, textSize);
        ShowCursor('Arrow',window);
        Screen('TextSize', window, textSize);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请估计该抽奖机中奖概率'), 'center', yPosition - 300, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);
        end

        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range3 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range3 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range3 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        [x, y, buttons] = GetMouse();
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            error('Experiment:UserAbort', 'Experiment terminated by ESC during estimation');
        end
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                click1 = true;
                selectedPoint1 = [x, y];
                waitForMouseRelease(window);
                estimation.point3 = calcPercent(x, xStart, xEnd);
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
            else
                click2 = true;
                selectedPoint2 = [x, y];
                waitForMouseRelease(window);
            end
        end

        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
                waitForMouseRelease(window);
            elseif isEstimatingRange && click2
                isRunning = false;
                waitForMouseRelease(window);
            end
        end

        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight, textSize);
        end
        DrawFormattedText(window,double('你选择抽奖机的标注中奖概率为:'),  Rect(3) *0.05, Rect(4)*0.1, textColor);
        Screen('TextStyle', window, 1);
        Screen('TextSize', window, 55);
        DrawFormattedText(window, double(text2),  Rect(3)*0.1, Rect(4)*0.20, textColor);
        Screen('TextStyle', window, 0);
        Screen('TextSize', window, textSize);
        Screen('Flip', window);
        debugV3('capture',window,sprintf('r2_pre_range%d_point%d_bound%d',dbgRange,dbgClick1,dbgClick2));
        WaitSecs(0.01);
    end

    HideCursor;

    

    %% 过渡（第二轮）
    Screen('FillRect', window, [128 128 128]);
    Screen('TextStyle', window, 0);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('接下来进入第二轮游戏，请回顾游戏规则：') , 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为中奖，你投入的代币将翻倍返还'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为未中奖，你将消耗一枚代币'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('若你在本次互动中不投币，你的代币总数不会发生改变'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('你的游戏本金为100枚代币'), 'center', Rect(4) * 0.65, textColor);
    DrawFormattedText(window, double('你需要尽可能获得更多代币'), 'center', Rect(4) * 0.75, textColor);
    DrawFormattedText(window, double('按空格键开始游玩'), 'center', Rect(4) * 0.90, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round2_transition_rules');

    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                sca;
                error('Experiment:UserAbort','ESC');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end

    
    HideCursor;
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('即将进入第二轮投注游戏'), 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('请你继续配合以下几点要求：'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('将下巴舒适地靠在托架上，额头贴紧前托'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('在实验开始后，请尽量保持头部和身体不动，避免大幅度晃动'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('你可以像日常使用电脑时一样自然地转动眼球与眨眼'), 'center', Rect(4) * 0.65, textColor);
    DrawFormattedText(window, double('游戏过程中设有休息时间，眼睛疲劳时可在休息时放松'), 'center', Rect(4) * 0.73, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4) * 0.85, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round2_rules_1');
    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                error('Experiment:UserAbort', '实验被用户按 ESC 终止');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end
    
    HideCursor;
    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('在进入游戏前将进行眼部校准环节'), 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('屏幕上会依次出现若干个圆点，请用你的眼睛紧跟圆点的移动'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('当圆点静止时，请盯住圆点的中心，直到它消失或移动'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('准备好后请按空格键进入校正程序'), 'center', Rect(4) * 0.75, textColor);
    Screen('Flip', window);
    debugV3('capture',window,'round2_rules_2');
    WaitSecs(0.3);
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))
                error('Experiment:UserAbort', '实验被用户按 ESC 终止');
            elseif keyCode(P_key)
                safeSetupV34(window,el);
                Screen('FillRect', window, [128 128 128]);
                Screen('Flip', window);
            end
        end
        WaitSecs(0.01);
    end
    
    % ======== 第二轮眼动校准（第二组无反馈阶段开始前） ========
    % 先清屏
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);
    safeSetupV34(window,el);
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);  % Display PC Reclaim (P0)
    % ==========================================================

    [nores2, log3] = noresponse(window, Rect, prob2, selectedButton2, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, plan.starts(3), 3, 'NORES', plan.counts(3), plan);
    recoverV34(root);

    [haveres2, totalScore2, log4] = response(window, Rect, prob3, round2, prob2, selectedButton2, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, plan.starts(4), 4, 'RES', plan);
    recoverV34(root);

    
    %% 后测（第二轮）
    positions = [0.25 0.5 0.75];
    labels = {'25%', '50%', '75%'};
    isRunning = true;
    isEstimatingRange = false;
    click1 = false;
    click2 = false;
    selectedPoint1 = [];
    selectedPoint2 = [];
    point2 = [];
    range2 = [];

    while isRunning
        dbgRange=isEstimatingRange; dbgClick1=click1; dbgClick2=click2;
        drawAxis(window, xStart, xEnd, yPosition, positions, labels, textSize);
        ShowCursor('Arrow',window);
        Screen('TextSize', window, textSize);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请再次估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);
        end

        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range4 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range4 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range4 = [rangeStart, rangeEnd];
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        [x, y, buttons] = GetMouse();
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            error('Experiment:UserAbort', 'Experiment terminated by ESC during estimation');
        end
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                click1 = true;
                selectedPoint1 = [x, y];
                waitForMouseRelease(window);
                estimation.point4 = calcPercent(x, xStart, xEnd);
                atomicV34(fullfile(root,'estimation_partial.mat'),struct('estimation',estimation));
            else
                click2 = true;
                selectedPoint2 = [x, y];
                waitForMouseRelease(window);
            end
        end

        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
                waitForMouseRelease(window);
            elseif isEstimatingRange && click2
                isRunning = false;
                waitForMouseRelease(window);
            end
        end

        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight, textSize);
        end
        label_fontsize = 35;
        label_x = Rect(3)*0.02;
        label_y = 90;
        Screen('TextSize', window, label_fontsize);
        DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
        Screen('TextSize', window, textSize);
        trial_wid = 150;
        trial_hei = 179;                  % round(150 * 4620 / 3864) 预计算
        trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];
        PicTexture = Screen('MakeTexture', window, imgRGBA_0{selectedButton2});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, PicTexture, [], trial_pos);
        Screen('Close', PicTexture);
        
        Screen('Flip', window);
        debugV3('capture',window,sprintf('r2_post_range%d_point%d_bound%d',dbgRange,dbgClick1,dbgClick2));
        WaitSecs(0.01);
    end



    Screen('FillRect', window, [128 128 128]);
    DrawFormattedText(window, double('本次实验分配的游戏轮数为：2轮'), 'center', Rect(4) * 0.3, [0 0 0]);
    DrawFormattedText(window, double('你已完成本次游戏的全部轮次'), 'center', Rect(4) * 0.4, [0 0 0]);
    DrawFormattedText(window, double('实验结束，感谢参与'), 'center', Rect(4) * 0.5, [0 0 0]);
    Screen('Flip', window);
    debugV3('capture',window,'finished');
    WaitSecs(2);
    
    % ======== 创建数据保存目录 ======== 
    eyeDataDir = fullfile(pwd, 'eyedata');
    behavDataDir = fullfile(pwd, 'behavdata');
    if dummymode || dbg.active, eyeDataDir=root; behavDataDir=root; end
    if ~exist(eyeDataDir, 'dir'), mkdir(eyeDataDir); end
    if ~exist(behavDataDir, 'dir'), mkdir(behavDataDir); end
    % ===================================

    mouseTrials=cell(1,sum(plan.counts));
    for mt=1:numel(mouseTrials)
        loaded=load(fullfile(root,sprintf('mouse_T%03d.mat',mt)),'mouse');
        assert(loaded.mouse.trial==mt,'Mouse trial mismatch');
        mouseTrials{mt}=loaded.mouse;
    end
    payload=struct('estimation',estimation,'nores1',nores1,'haveres1',haveres1, ...
        'totalScore1',totalScore1,'nores2',nores2,'haveres2',haveres2,'totalScore2',totalScore2, ...
        'plan',plan,'log1',log1,'log2',log2,'log3',log3,'log4',log4);
    payload.mouseTrials=mouseTrials;
    atomicV34(fullfile(root,'behavior.mat'),payload);
    recoverV34(root);
    subjectNumber=data{1}; gender=data{2}; age=data{3}; handedness=data{4};
    datafile=['EXp_sub' subjectNumber '_' gender '_' age '_' handedness];
    if ~dbg.active
        assert(copyfile(fullfile(root,'behavior.mat'),fullfile(behavDataDir,[datafile '.mat'])),'Behavior backup failed');
        debugV3('meta','BEHAVIOR_SAVED');
    end
    % Behavior is committed before any EDF finalization.
    % Close display first, so a native EDF transfer hang does not trap participant.
    sca; Priority(0); ShowCursor;
    transferSuccess=finishEyeV34(eyeDataDir,edfFile);
    if ~transferSuccess
        fprintf(2,'EDF not automatically verified. Preserve Host EDF %s; see eye_faults.tsv.\n',edfFile);
    end
    debugV3('meta',sprintf('transferSuccess=%d',transferSuccess));
    if ~dbg.active, debugV3('finish'); end
catch ME
    % FIRST salvage behavior. Never execute SDK calls in an exception handler:
    % the error may have originated inside native code. Host EDF is retained.
    try
        if exist('root','var') && exist(fullfile(root,'plan.mat'),'file')
            recoverV34(root);
            if exist('edfFile','var')
                atomicV34(fullfile(root,'manual_edf_recovery.mat'),struct('edfFile',edfFile,'reason',ME.message));
                eyeV34('note',['ABORT_EDF_MANUAL_EXPORT_REQUIRED ' edfFile]);
            end
        end
    catch SAVE_ERR
        fprintf(2,'Partial summary failed: %s\n',SAVE_ERR.message);
    end
    if exist('edfFile','var')
        fprintf(2,'Preserve Host EDF %s; no native cleanup on abort.\n',edfFile);
    end
    try sca; catch, end
    try Priority(0); catch, end
    try
        if exist('root','var') && exist(root,'dir')
            debugV3('meta',['RUN_FAILED: ' ME.message]); debugV3('finish');
        end
    catch
    end
    rethrow(ME);
end


%% 估计板块的函数
%绘制数轴
function drawAxis(window, xStart, xEnd, yPosition,positions, labels, textSize)
Screen('DrawLine', window, [0 0 0], xStart, yPosition, xEnd, yPosition, 5);
Screen('TextSize', window, textSize);
DrawFormattedText(window, '0%', xStart, yPosition + 60, [0 0 0]);
DrawFormattedText(window, '100%', xEnd - 50, yPosition + 60, [0 0 0]);
for i = 1:length(positions)
    xPos = xStart + (xEnd - xStart) * positions(i);
    Screen('DrawLine', window, [0 0 0], xPos, yPosition - 15, xPos, yPosition, 5);
    DrawFormattedText(window, labels{i}, xPos - 20, yPosition + 60, [0 0 0]);
end
end

function drawSelectedPoint(window, x, ~, xStart, xEnd, yPosition)
Screen('DrawLine', window, [0 0 0], x, yPosition - 15, x, yPosition, 5);
percent = calcPercent(x, xStart, xEnd);
DrawFormattedText(window, [num2str(percent), '%'], x - 20, yPosition - 50, [0 0 0]);
end

function drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight, textSize)
Screen('FillRect', window, [128 128 128], [confirmButtonX confirmButtonY confirmButtonX + confirmButtonWidth confirmButtonY + confirmButtonHeight]);
Screen('FrameRect', window, [0 0 0], [confirmButtonX confirmButtonY confirmButtonX + confirmButtonWidth confirmButtonY + confirmButtonHeight], 3);
Screen('TextSize', window, textSize);
textBounds = Screen('TextBounds', window, double('确认'));
textWidth = textBounds(3) - textBounds(1);
textHeight = textBounds(4) - textBounds(2);
textPosX = confirmButtonX + (confirmButtonWidth - textWidth) / 2;
textPosY = confirmButtonY + (confirmButtonHeight - textHeight) / 2;
DrawFormattedText(window, double('确认'), textPosX, textPosY + 40, [0 0 0]);
end

function percent = calcPercent(x, xStart, xEnd)
percent = round((x - xStart) / (xEnd - xStart) * 100);
end

function waitForMouseRelease(window)
[~, ~, buttons] = GetMouse(window);
while any(buttons)
    WaitSecs(0.01);
    [~, ~, buttons] = GetMouse(window);
end
end

function drawArc(window, x1, x2, yPosition)
if x1 == x2
    lineWidth = 5;
    Screen('DrawLine', window, [0 0 0], x1, yPosition - 20, x1, yPosition + 20, lineWidth);
else
    bracketHeight = 50;
    bracketWidth = abs((x2 - x1) * 2);
    if bracketWidth == 0
        bracketWidth = 1;
    end
    if bracketHeight == 0
        bracketHeight = 1;
    end
    rect = [x1 - bracketWidth / 2, yPosition - bracketHeight, x1 + bracketWidth / 2, yPosition + bracketHeight];
    if all(rect >= 0) && all(rect([3, 4]) > rect([1, 2]))
        Screen('FillArc', window, [0 0 0], rect, -90, 180);
        widthArc = 8;
        rect2 = [x1 - bracketWidth / 2 + widthArc, yPosition - bracketHeight + widthArc, x1 + bracketWidth / 2 - widthArc, yPosition + bracketHeight - widthArc];
        if all(rect2 >= 0) && all(rect2([3, 4]) > rect2([1, 2]))
            Screen('FillArc', window, [128 128 128], rect2, -90, 180);
        end
    end
end
end

function DrawButtonText(window, text, buttonX, buttonY, buttonWidth, buttonHeight, textSize, textColor)
Screen('TextSize', window, textSize);
textBounds = Screen('TextBounds', window, text);
textWidth = textBounds(3) - textBounds(1);
textHeight = textBounds(4) - textBounds(2);
textPosX = buttonX + (buttonWidth - textWidth) / 2;
textPosY = buttonY + (buttonHeight - textHeight) / 2;
DrawFormattedText(window, text, textPosX, textPosY, textColor);
end

function showTimedBreakAndContinue(window, Rect, textColor, textSize, breakDurationSec, breakLines, endLines)
HideCursor;
Screen('TextSize', window, textSize);

breakStart = GetSecs;
lastRemaining = inf;
while true
    elapsed = GetSecs - breakStart;
    remaining = max(0, ceil(breakDurationSec - elapsed));
    if remaining <= 0
        break;
    end

    if remaining ~= lastRemaining
        Screen('FillRect', window, [128 128 128]);
        drawCenteredLines(window, textColor, textSize, breakLines, Rect(4) * 0.38);
        DrawFormattedText(window, double(sprintf('剩余休息时间：%d 秒', remaining)), ...
            'center', Rect(4) * 0.65, textColor);
        DrawFormattedText(window, double('休息结束后页面会自动跳转'), ...
            'center', Rect(4) * 0.73, textColor);
        Screen('Flip', window);
    debugV3('capture',window,'round_break');
        lastRemaining = remaining;
    end

    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown && keyCode(KbName('ESCAPE'))
        error('Experiment:UserAbort', '实验被用户按 ESC 终止');
    end
    WaitSecs(0.05);
end

Screen('FillRect', window, [128 128 128]);
drawCenteredLines(window, textColor, textSize, endLines, Rect(4) * 0.38);
DrawFormattedText(window, double('按空格键继续'), 'center', Rect(4) * 0.68, textColor);
Screen('Flip', window);
    debugV3('capture',window,'round_break_end');
WaitSecs(0.3);

while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('Space'))
            break;
        elseif keyCode(KbName('ESCAPE'))
            error('Experiment:UserAbort', '实验被用户按 ESC 终止');
        end
    end
    WaitSecs(0.01);
end
end

function drawCenteredLines(window, textColor, textSize, lines, centerY)
Screen('TextSize', window, textSize);
lineSpacing = round(textSize * 1.35);
startY = centerY - (numel(lines) - 1) * lineSpacing / 2;
for idx = 1:numel(lines)
    DrawFormattedText(window, double(lines{idx}), 'center', ...
        startY + (idx - 1) * lineSpacing, textColor);
end
end
