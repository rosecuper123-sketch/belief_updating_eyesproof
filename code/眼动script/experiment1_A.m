            clear;
clc;
sca;

% 初始化
Screen('Preference', 'SkipSyncTests', 1);
Screen('Preference', 'TextEncodingLocale', 'UTF-8');
test = 1;
try

    % 设置初始参数
    textColor = [0 0 0];%黑色
    textSize= 65;
    prob1 = 70 ; 
    prob2 = 30 ; 
    prob3 = 60 ; 
    text1 = sprintf('%d%%', prob1);
    text2 = sprintf('%d%%', prob2);
    text3 = sprintf('%d%%', prob3);   

    % 眼动模式开关（设为0时连接真实EyeLink，设为1时本地调试）
    dummymode = 1;

    round1 = 20 ;%正式实验中60次：对手1的有反馈轮次，测试时一定要 20 的倍数
    round2 = 20 ;%正式实验中120次：



    % 获取被试信息
    prompt = {'Subject Number','Gender[1 = m, 2 = f]','Age','Handeness[1 = left, 2 = right]'};
    title = 'Exp infor'; % The title of the dialog box
    definput = {'','','',''}; % Default input value(s)
    % Using inputdlg() to obtain information and save it to cell array
    data = inputdlg(prompt,title,[1, 50],definput)';

    % ======== 输入校验：被试编号为空则终止 ========
    if isempty(data{1}) || ~isfinite(str2double(data{1}))
        uiwait(errordlg('错误：被试编号不能为空，程序已终止'));
        sca;
        error('被试编号为空，程序终止');
    end
    % ===============================================

%     slotMachineImages = cell(6, 1);
%     slotMachineImages{1} = imread('1.2.png');
%     slotMachineImages{2} = imread('1.2.png');
%     slotMachineImages{3} = imread('1.2.png');
%     slotMachineImages{4} = imread('1.2.png');
%     slotMachineImages{5} = imread('1.2.png');
%     slotMachineImages{6} = imread('1.2.png');
% 
% %创建透明图库
%     imgRGBA_0 = cell(6,1);
% 
% % 创建透明度通道
%     % for k = 1:6
%     %     imgRGB = slotMachineImages{k};
%     %     alphaMask = all(imgRGB == 0, 3);
%     %     alpha = uint8(~alphaMask) * 255;
%     %     imgRGBA_0{k} = cat(3, imgRGB, alpha);
%     % end
%     imgRGBA_0 = cell(6, 1);
%     for k = 1:6
%         [imgRGB, ~, alpha] = imread(sprintf('%d.png', k));
%         if isempty(alpha)
%             % 如果图片不幸没有 Alpha 通道，默认全不透明
%             alpha = uint8(ones(size(imgRGB, 1), size(imgRGB, 2)) * 255);
%         end
%         imgRGBA_0{k} = cat(3, imgRGB, alpha);
%     end

% ==========================================
    % 统一读取带数字编号的眼动线框老虎机图片
    % ==========================================
    % 使用元胞数组精准定义你要求的文件名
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
    Screen('TextFont', window, 'Simsun');
    
    % ======== EyeLink 初始化 ========
    el = EyelinkInitDefaults(window);
    el.backgroundcolour = [128 128 128];
    el.foregroundcolour = [0 0 0];
    el.msgfontcolour    = [0 0 0];
    EyelinkUpdateDefaults(el);
    
    if EyelinkInit(dummymode) ~= 0
        % ====== 瞳孔数据流完整性配置 ======
        Eyelink('Command', 'sample_rate = 1000');
        % 记录到 EDF 文件的事件和样本
        Eyelink('Command', 'file_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');
        Eyelink('Command', 'file_sample_data  = LEFT,RIGHT,GAZE,HREF,AREA,GAZERES,STATUS,INPUT');
        % 联机实时传输的事件和样本
        Eyelink('Command', 'link_event_filter = LEFT,RIGHT,FIXATION,SACCADE,BLINK,MESSAGE,BUTTON,INPUT');
        Eyelink('Command', 'link_sample_data  = LEFT,RIGHT,GAZE,GAZERES,AREA,STATUS,INPUT');
        Eyelink('Command', 'recording_parse_type = GAZE');
        Eyelink('Command', 'heuristic_filter = 0');
        
        % 创建 EDF 数据文件
        edfFile = sprintf('S%02d.edf', str2double(data{1}));
        Eyelink('Openfile', edfFile);
    else
        sca;
        error('Eyelink Init failed');
    end
    % ================================
    
    HideCursor;

    % Horizontal axis position,用来计算横轴的始末位置，利用scr een windowsize函数功能反馈屏幕纵横的像素容量
    [screenX, screenY] = Screen('WindowSize', window);
    [xcenter, ycenter] = WindowCenter(window);
    
    % 注视点锁定参数（用于gaze-contingent fixation check）
    fixeyelength = round(screenY * 0.12);    % 中央注视区直径（~12%屏高 ≈ 2.6°视角，放宽以兼容校准偏差）
    fixation_duration_threshold = 0.5;         % 持续注视 500ms
    
    % Re-calibration 热键
    P_key = KbName('P');
    xStart = screenX * 0.2;
    xEnd = screenX * 0.8;
    yPosition = screenY * 0.5;

    % Confirm button position
    confirmButtonX = 4 * Rect(3) / 5;
    confirmButtonY = Rect(4) / 3;
    confirmButtonWidth = 300;
    confirmButtonHeight = 150;
    buttonWidth = 300;
    buttonHeight = 150;
    %实验开始指导语
    Screen('TextSize', window, textSize);%设置字体格式

    HideCursor;
    % 清空背景为灰色，避免Eyelink校准后残留黑色底色导致闪烁
    Screen('FillRect', window, [128 128 128]);
    % 纯文本开场指导语呈现
    DrawFormattedText(window, double('欢迎参与本次抽奖投注游戏！'), 'center', Rect(4) * 0.25, textColor);
    DrawFormattedText(window, double('你将扮演一位抽奖机玩家进行多轮游戏'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('你的目的是利用有限的抽奖机互动机会获取尽可能多的代币'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('你需要在每轮游戏前选择一个未知概率的抽奖机，并根据指导进行投注与抽奖'), 'center', Rect(4) * 0.55, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4) * 0.75, textColor);
    Screen('Flip', window);
    while true
        % 等待按键输入
        [keyIsDown, ~, keyCode] = KbCheck;%忽略第二个输出变量
        if keyIsDown
            if keyCode(KbName('Space'))%keyCode返回对应按键的布尔值
                break;
            elseif keyCode(KbName('ESCAPE'))  % 检查是否按下退出键
                sca;
                return;
            elseif keyCode(P_key)  % 实验员按P键重新校准
                EyelinkDoTrackerSetup(el);
                KbWait;
            end
        end
    end%matlab特点，用于识别if或while等语法块结构

    % 选老虎机
    %%%test

    [namesleft,selectedButton1] = choosename(window, Rect, textSize, textColor, prob1,1,0,imgRGBA_0, el, P_key);
    
    % ======== 第一次眼动校准（第一轮前测前） ========
    % 先清屏，避免残留旧画面干扰校准
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);
    % 调用校准（参考newexp3_ac.m第195-196行：校准后需KbWait等待确认）
    EyelinkDoTrackerSetup(el);
    KbWait;  % 等待实验员按键确认校准/验证完成
    % ===============================================
    
    %% 前测
    % ======== Start Recording (先于Fixation开启) ========
    Eyelink('StartRecording');
    WaitSecs(0.1);  % 确保Host PC稳定写入
    % ====================================================
    
    % ======== Gaze-Contingent 注视点锁定 ========
    eye_used = Eyelink('EyeAvailable');
    if eye_used == el.BINOCULAR
        eye_used = el.LEFT_EYE;
    end
    Eyelink('Command', 'clear_screen 0');
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(xcenter-fixeyelength/2), round(ycenter-fixeyelength/2), ...
        round(xcenter+fixeyelength/2), round(ycenter+fixeyelength/2));
    Eyelink('Message', 'FIXATION_CHECK_START');
    fixOK = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    if ~fixOK
        Eyelink('Message', 'ESTIMATION_FIXATION_TIMEOUT');
    end
    % ===============================================
    
    Eyelink('Message', 'ESTIMATION_PHASE_START');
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
        % ===== 实时眼动轮询 + CheckRecording =====
        error = Eyelink('CheckRecording');
        if error ~= 0
            break;
        end
        if Eyelink('NewFloatSampleAvailable') > 0
            evt = Eyelink('NewestFloatSample');
            if eye_used ~= -1
                x_eye = evt.gx(eye_used+1);
                y_eye = evt.gy(eye_used+1);
            end
        end
        % ==========================================
        
        % 绘制背景（灰色背景，无背景图）
        % 画轴
        drawAxis(window, xStart, xEnd, yPosition, positions, labels);

        % 文本展示
        Screen('TextSize', window, 65);
        ShowCursor('Arrow',window);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);%%改表述：估计机器本次合作概率
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);%%可能需要补充对概率区间的解释
        end

        % 选择点展示 
        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            % 画弧
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            % 展示范围
            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range1 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range1 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range1 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        % 确认鼠标点击

        [x, y, buttons] = GetMouse;
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                % Record first click position and show percentage
                click1 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_1');
                selectedPoint1 = [x, y];
                estimation.point1 = calcPercent(x, xStart, xEnd);
            else
                % Record second click position and show range
                click2 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_2');
                selectedPoint2 = [x, y];
            end
        end

        % 按下按钮
        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
            elseif isEstimatingRange && click2
                isRunning = false; % End experiment
                Eyelink('Message', 'ESTIMATION_PHASE_END');
            end
        end

        % 确认按钮
        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight);
            % ===== Host PC UI 绘制：确认按钮线框 =====
            Eyelink('Command', 'draw_box %d %d %d %d 15', ...
                round(confirmButtonX), round(confirmButtonY), ...
                round(confirmButtonX + confirmButtonWidth), round(confirmButtonY + confirmButtonHeight));
            % ==========================================
        end
        % 显示对手（改成"本轮机器概率"）
        
        DrawFormattedText(window,double('你选择的抽奖机中奖概率为:'),  Rect(3) *0.1, Rect(4)*0.15, textColor);
        Screen('TextStyle', window, 1); % 加粗
        Screen('TextSize', window, 80);
        DrawFormattedText(window, double(text1),  Rect(3)*0.2, Rect(4)*0.2, textColor);
        Screen('TextStyle', window, 0);
        Screen('TextSize', window, 65);
        Screen('Flip', window);
        

    end
    
    % ======== Stop Recording ========
    Eyelink('StopRecording');
    % ================================

    %% 过渡
    HideCursor;
    
    % 清空为灰色背景，避免闪烁
    Screen('FillRect', window, [128 128 128]);
    % 绘制背景（灰色背景，无背景图）
    DrawFormattedText(window, double('开始游戏前，请先认真查看游戏规则：') , 'center', Rect(4) * 0.3, textColor);
   
    % DrawFormattedText(window, double('无论你是否选择投注，抽奖机都会显示开奖结果'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为中奖，你投入的代币将翻倍返还'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为未中奖，你将消耗一枚代币'), 'center', Rect(4) * 0.4, textColor);
    DrawFormattedText(window, double('若你在本次互动中不投币，你的代币总数不会发生改变'), 'center', Rect(4) * 0.45, textColor);
%%%%%%无论对方怎么选择，
    
    DrawFormattedText(window, double('你的游戏本金为100枚代币'), 'center', Rect(4) * 0.5, textColor);
    DrawFormattedText(window, double('你需要尽可能获得更多代币'), 'center', Rect(4) * 0.55, textColor);
    

    DrawFormattedText(window, double('按空格键开始游玩'), 'center', Rect(4) * 0.7, textColor);
    
    Screen('Flip', window);


    while true
        % 等待按键输入
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))  % 检查是否按下退出键
                sca;
                return;
            elseif keyCode(P_key)  % 实验员按P键重新校准
                EyelinkDoTrackerSetup(el);
                KbWait;
            end
        end
    end

    
    %20次无反馈 
    [nores1] = noresponse(window, Rect, prob1, selectedButton1, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold);
 
    %60次有反馈
    [haveres1, totalScore1] = response(window, Rect, prob1, round1, prob1, selectedButton1, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold);
   
    
    
    %% 后测
    % ======== Start Recording (先于Fixation开启) ========
    Eyelink('StartRecording');
    WaitSecs(0.1);  % 确保Host PC稳定写入
    % ====================================================
    
    % ======== Gaze-Contingent 注视点锁定 ========
    fixOK = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    if ~fixOK
        Eyelink('Message', 'ESTIMATION_FIXATION_TIMEOUT');
    end
    % ===========================================
    
    Eyelink('Message', 'ESTIMATION_PHASE_START');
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
        % ===== 实时眼动轮询 + CheckRecording =====
        error = Eyelink('CheckRecording');
        if error ~= 0
            break;
        end
        if Eyelink('NewFloatSampleAvailable') > 0
            evt = Eyelink('NewestFloatSample');
            if eye_used ~= -1
                x_eye = evt.gx(eye_used+1);
                y_eye = evt.gy(eye_used+1);
            end
        end
        % ==========================================
        
        % 绘制背景（灰色背景）
        % 画线
        drawAxis(window, xStart, xEnd, yPosition, positions, labels);
        ShowCursor('Arrow',window);
        % 文本提示
        Screen('TextSize', window, 65);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请再次估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);
        end

        % 确认点展示
        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            % 画弧
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            % 展示范围
            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range2 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range2 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range2 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        % 鼠标确认
        [x, y, buttons] = GetMouse;
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                % Record first click position and show percentage
                click1 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_1');
                selectedPoint1 = [x, y];
                estimation.point2 = calcPercent(x, xStart, xEnd);
            else
                % Record second click position and show range
                click2 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_2');
                selectedPoint2 = [x, y];

            end
        end

        % 确认按钮点击
        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
            elseif isEstimatingRange && click2
                isRunning = false; % End experiment
                Eyelink('Message', 'ESTIMATION_PHASE_END');
            end
        end

        %绘制确认按钮
        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight);
            % ===== Host PC UI 绘制：确认按钮线框 =====
            Eyelink('Command', 'draw_box %d %d %d %d 15', ...
                round(confirmButtonX), round(confirmButtonY), ...
                round(confirmButtonX + confirmButtonWidth), round(confirmButtonY + confirmButtonHeight));
            % ==========================================
        end
        % 显示机器信息（小字号，紧凑左上角）
        label_fontsize = 40;
        label_x = Rect(3)*0.02;
        label_y = Rect(4)*0.02;
        Screen('TextSize', window, label_fontsize);
        DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
        Screen('TextSize', window, textSize);
        trial_wid = 150;
        trial_hei = 179;                  % round(150 * 4620 / 3864) 预计算
        trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];
        PicTexture = Screen('MakeTexture', window, imgRGBA_0{selectedButton1});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, PicTexture, [], trial_pos);
        Screen('Flip', window);
    end
    
    % ======== Stop Recording ========
    Eyelink('StopRecording');
    % ================================
    HideCursor;




    %% 第二次实验！！！！！！
    % 清空为灰色背景，避免闪烁
    Screen('FillRect', window, [128 128 128]);
    % 绘制背景（灰色背景）
    DrawFormattedText(window, double('你已经完成1组游戏！') , 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('接下来将更换抽奖机再次进行投注游戏'), 'center', Rect(4) * 0.4, textColor);
    DrawFormattedText(window, double('你需要重新选择一台抽奖机，并根据指导完成游戏'), 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4) * 0.55, textColor);
    Screen('Flip', window);
    while true
        % 等待按键输入
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(P_key)  % 实验员按P键重新校准
                EyelinkDoTrackerSetup(el);
                KbWait;
            end
        end
    end

    % 选人
    [namesleft,selectedButton2] = choosename(window, Rect, textSize, textColor, prob2,2,selectedButton1,imgRGBA_0, el, P_key);

    % ======== 第二次眼动校准（第二轮前测前） ========
    % 先清屏
    Screen('FillRect', window, [128 128 128]);
    Screen('Flip', window);
    % 调用校准
    EyelinkDoTrackerSetup(el);
    KbWait;  % 等待实验员按键确认校准/验证完成
    % ================================================

    %% 前测
    % ======== Start Recording (先于Fixation开启) ========
    Eyelink('StartRecording');
    WaitSecs(0.1);  % 确保Host PC稳定写入
    % ====================================================
    
    % ======== Gaze-Contingent 注视点锁定 ========
    fixOK = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    if ~fixOK
        Eyelink('Message', 'ESTIMATION_FIXATION_TIMEOUT');
    end
    % ===========================================
    
    Eyelink('Message', 'ESTIMATION_PHASE_START');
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
        % ===== 实时眼动轮询 + CheckRecording =====
        error = Eyelink('CheckRecording');
        if error ~= 0
            break;
        end
        if Eyelink('NewFloatSampleAvailable') > 0
            evt = Eyelink('NewestFloatSample');
            if eye_used ~= -1
                x_eye = evt.gx(eye_used+1);
                y_eye = evt.gy(eye_used+1);
            end
        end
        % ==========================================
        
        % 绘制背景（灰色背景）
        % 画轴
        drawAxis(window, xStart, xEnd, yPosition, positions, labels);
        ShowCursor('Arrow',window);
        % 文本展示
        Screen('TextSize', window, 65);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请估计该抽奖机中奖概率'), 'center', yPosition - 300, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);
        end

        % 选择点展示
        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            % 画弧
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            % 展示范围
            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range3 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range3 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range3 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        % 确认鼠标点击
        [x, y, buttons] = GetMouse;
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                % Record first click position and show percentage
                click1 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_1');
                selectedPoint1 = [x, y];
                estimation.point3 = calcPercent(x, xStart, xEnd);
            else
                % Record second click position and show range
                click2 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_2');
                selectedPoint2 = [x, y];
            end
        end

        % 按下按钮
        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
            elseif isEstimatingRange && click2
                isRunning = false; % End experiment
                Eyelink('Message', 'ESTIMATION_PHASE_END');
            end
        end

        % 确认按钮
        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight);
            % ===== Host PC UI 绘制：确认按钮线框 =====
            Eyelink('Command', 'draw_box %d %d %d %d 15', ...
                round(confirmButtonX), round(confirmButtonY), ...
                round(confirmButtonX + confirmButtonWidth), round(confirmButtonY + confirmButtonHeight));
            % ==========================================
        end
        % 显示对手
        DrawFormattedText(window,double('你选择的抽奖机中奖概率为:'),  Rect(3) *0.1, Rect(4)*0.15, textColor);
        Screen('TextStyle', window, 1); % 1表示加粗
        Screen('TextSize', window, 80); % 设置文本大小（以像素为单位）
        DrawFormattedText(window, double(text2),  Rect(3)*0.2, Rect(4)*0.2, textColor);
        Screen('TextStyle', window, 0);
        Screen('TextSize', window, 65);
        Screen('Flip', window);

    end
    
    % ======== Stop Recording ========
    Eyelink('StopRecording');
    % ================================
    HideCursor;

    %% 过渡
    % 清空为灰色背景，避免闪烁
    Screen('FillRect', window, [128 128 128]);
    % 绘制背景（灰色背景）
    Screen('TextStyle', window, 0);
    DrawFormattedText(window, double('游戏规则：') , 'center', Rect(4) * 0.3, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为中奖，你投入的代币将翻倍返还'), 'center', Rect(4) * 0.35, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为未中奖，你将消耗一枚代币'), 'center', Rect(4) * 0.4, textColor);
    DrawFormattedText(window, double('若你在本次互动中不投币，你的代币总数不会发生改变'), 'center', Rect(4) * 0.45, textColor);

    DrawFormattedText(window, double('你的游戏本金为100枚代币'), 'center', Rect(4) * 0.5, textColor);
    DrawFormattedText(window, double('你需要尽可能获得更多代币'), 'center', Rect(4) * 0.55, textColor);

    DrawFormattedText(window, double('按空格键进入下一步'), 'center', Rect(4) * 0.7, textColor);
    
    Screen('Flip', window);


    while true
        % 等待按键输入
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            if keyCode(KbName('Space'))
                break;
            elseif keyCode(KbName('ESCAPE'))  % 检查是否按下退出键
                sca;
                return;
            elseif keyCode(P_key)  % 实验员按P键重新校准
                EyelinkDoTrackerSetup(el);
                KbWait;
            end
        end
    end




    %20次无反馈
    [nores2] = noresponse(window, Rect, prob2, selectedButton2, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold);

    %100次有反馈
    [haveres2, totalScore2] = response(window, Rect, prob3, round2, prob2, selectedButton2, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold);

    %% 后测
    % ======== Start Recording (先于Fixation开启) ========
    Eyelink('StartRecording');
    WaitSecs(0.1);  % 确保Host PC稳定写入
    % ====================================================
    
    % ======== Gaze-Contingent 注视点锁定 ========
    fixOK = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    if ~fixOK
        Eyelink('Message', 'ESTIMATION_FIXATION_TIMEOUT');
    end
    % ===========================================
    
    Eyelink('Message', 'ESTIMATION_PHASE_START');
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
        % ===== 实时眼动轮询 + CheckRecording =====
        error = Eyelink('CheckRecording');
        if error ~= 0
            break;
        end
        if Eyelink('NewFloatSampleAvailable') > 0
            evt = Eyelink('NewestFloatSample');
            if eye_used ~= -1
                x_eye = evt.gx(eye_used+1);
                y_eye = evt.gy(eye_used+1);
            end
        end
        % ==========================================
        
        % 绘制背景（灰色背景）
        % 画线
        drawAxis(window, xStart, xEnd, yPosition, positions, labels);
        ShowCursor('Arrow',window);
        % 文本提示
        Screen('TextSize', window, 65);
        if ~isEstimatingRange
            DrawFormattedText(window, double('请再次估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);
        else
            DrawFormattedText(window, double('请估计中奖概率的80%概率区间'), 'center', yPosition - 300, [0 0 0]);
        end

        % 确认点展示
        if click1
            drawSelectedPoint(window, selectedPoint1(1), selectedPoint1(2), xStart, xEnd, yPosition);
        end
        if click2
            drawSelectedPoint(window, selectedPoint2(1), selectedPoint2(2), xStart, xEnd, yPosition);
            % 画弧
            drawArc(window, selectedPoint1(1), selectedPoint2(1), yPosition);

            % 展示范围
            point1 = calcPercent(selectedPoint1(1), xStart, xEnd);
            point2 = calcPercent(selectedPoint2(1), xStart, xEnd);
            if point1 > point2
                rangeStart = point2;
                rangeEnd = min((2 * point1 - point2), 100);
                estimation.range4 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            elseif point1 < point2
                rangeStart = max((2 * point1 - point2), 0);
                rangeEnd = point2;
                estimation.range4 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            else
                rangeStart = point1;
                rangeEnd = point1;
                estimation.range4 = [rangeStart, rangeEnd];
                DrawFormattedText(window, ['[', num2str(rangeStart), '%, ', num2str(rangeEnd), '%]'], 'center', yPosition + 300, [0 0 0]);
            end
        end

        % 鼠标确认
        [x, y, buttons] = GetMouse;
        if buttons(1) && x >= xStart && x <= xEnd && y >= yPosition - 50 && y <= yPosition + 50
            if ~isEstimatingRange
                % Record first click position and show percentage
                click1 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_1');
                selectedPoint1 = [x, y];
                estimation.point4 = calcPercent(x, xStart, xEnd);
            else
                % Record second click position and show range
                click2 = true;
                Eyelink('Message', 'ESTIMATION_CLICK_2');
                selectedPoint2 = [x, y];

            end
        end

        % 确认按钮点击
        if buttons(1) && x >= confirmButtonX && x <= confirmButtonX + confirmButtonWidth && y >= confirmButtonY && y <= confirmButtonY + confirmButtonHeight
            if ~isEstimatingRange && click1
                isEstimatingRange = true;
            elseif isEstimatingRange && click2
                isRunning = false; % End experiment
                Eyelink('Message', 'ESTIMATION_PHASE_END');
            end
        end

        %绘制确认按钮
        if click1
            drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight);
            % ===== Host PC UI 绘制：确认按钮线框 =====
            Eyelink('Command', 'draw_box %d %d %d %d 15', ...
                round(confirmButtonX), round(confirmButtonY), ...
                round(confirmButtonX + confirmButtonWidth), round(confirmButtonY + confirmButtonHeight));
            % ==========================================
        end
        % 显示机器信息（小字号，紧凑左上角）
        label_fontsize = 40;
        label_x = Rect(3)*0.02;
        label_y = Rect(4)*0.02;
        Screen('TextSize', window, label_fontsize);
        DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
        Screen('TextSize', window, textSize);
        trial_wid = 150;
        trial_hei = 179;                  % round(150 * 4620 / 3864) 预计算
        trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];
        PicTexture = Screen('MakeTexture', window, imgRGBA_0{selectedButton2});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, PicTexture, [], trial_pos);
        
        Screen('Flip', window);
    end
    
    % ======== Stop Recording ========
    Eyelink('StopRecording');
    % ================================

    % 清空为灰色背景，避免闪烁
    Screen('FillRect', window, [128 128 128]);
    % 实验结束（灰色背景）
    DrawFormattedText(window, double('实验结束'), 'center', Rect(4) * 0.3, [0 0 0]);
    DrawFormattedText(window, double('感谢参与'), 'center', Rect(4) * 0.35, [0 0 0]);
    Screen('Flip', window);  % 确保内容显示
    WaitSecs(2);  % 防
    
    % ======== EyeLink 关闭与数据回传（含重试机制）=======
    % 先关闭EDF文件
    Eyelink('CloseFile');
    
    % 等待Host PC完成磁盘写入，避免传输时文件损坏
    WaitSecs(2);
    
    % 重试循环：最多3次传输EDF文件（0=保留Host端副本）
    maxRetries = 3;
    transferSuccess = false;
    for retry = 1:maxRetries
        status = Eyelink('ReceiveFile', edfFile, pwd, 0);
        if status ~= -1 && status ~= 0
            transferSuccess = true;
            fprintf('EDF文件传输成功: %s\n', edfFile);
            break;
        else
            fprintf('EDF文件传输第%d次失败，%d秒后重试...\n', retry, 2);
            WaitSecs(2);
        end
    end
    
    if ~transferSuccess
        warning('EDF文件可能未成功传输，请检查 %s 是否存在', edfFile);
        % 尝试最后一次，使用删除源文件模式
        Eyelink('ReceiveFile', edfFile, pwd, 1);
    end
    
    WaitSecs(0.5);
    Eyelink('ShutDown');
    % ====================================================
    
    % 关闭窗口
    sca;
    Priority(0); % 恢复正常优先级
    subjectNumber=data{1};
    gender=data{2};
    age=data{3};
    handedness=data{4};
    datafile=['EXp_sub' subjectNumber '_' gender '_' age '_' handedness];
    path=pwd;
    save([path '/data/' datafile '.mat' ],"estimation","nores1","haveres1","totalScore1","nores2","haveres2","totalScore2");%%为何显示找不到noresponse的输出变量nores1？
    %%%test
    
catch ME
    % ======== EyeLink 异常终止抢救逻辑 ========
    % （同样包含重试传输机制）
    try
        if Eyelink('IsConnected')
            fprintf('正在抢救EDF数据...\n');
            Eyelink('CloseFile');
            WaitSecs(2);
            for retry = 1:3
                status = Eyelink('ReceiveFile', edfFile, pwd, 0);
                if status ~= -1 && status ~= 0
                    fprintf('EDF文件抢救传输成功\n');
                    break;
                end
                WaitSecs(2);
            end
        end
    catch
    end
    Eyelink('ShutDown');
    % ==========================================
    sca;
    psychrethrow(psychlasterror);
    rethrow(ME);
end


%% 估计板块的函数
%绘制数轴
function drawAxis(window, xStart, xEnd, yPosition,positions, labels)

Screen('DrawLine', window, [0 0 0], xStart, yPosition, xEnd, yPosition, 5);
Screen('TextSize', window, 65);
DrawFormattedText(window, '0%', xStart, yPosition + 60, [0 0 0]);
DrawFormattedText(window, '100%', xEnd - 50, yPosition + 60, [0 0 0]);
for i = 1:length(positions)
    xPos = xStart + (xEnd - xStart) * positions(i);
    Screen('DrawLine', window, [0 0 0], xPos, yPosition - 15, xPos, yPosition, 5);
    DrawFormattedText(window, labels{i}, xPos - 20, yPosition + 60, [0 0 0]);
end
end

%展示百分点
function drawSelectedPoint(window, x, ~, xStart, xEnd, yPosition)
Screen('DrawLine', window, [0 0 0], x, yPosition - 15, x, yPosition, 5);

percent = calcPercent(x, xStart, xEnd);
DrawFormattedText(window, [num2str(percent), '%'], x - 20, yPosition - 50, [0 0 0]);
end

% 绘制扁平化确认按钮（灰底黑框黑字，保持恒定亮度）
function drawConfirmButton(window, confirmButtonX, confirmButtonY, confirmButtonWidth, confirmButtonHeight)

Screen('FillRect', window, [128 128 128], [confirmButtonX confirmButtonY confirmButtonX + confirmButtonWidth confirmButtonY + confirmButtonHeight]);
Screen('FrameRect', window, [0 0 0], [confirmButtonX confirmButtonY confirmButtonX + confirmButtonWidth confirmButtonY + confirmButtonHeight], 3);
Screen('TextSize', window, 65);

textBounds = Screen('TextBounds', window, double('确认'));
textWidth = textBounds(3) - textBounds(1);
textHeight = textBounds(4) - textBounds(2);

textPosX = confirmButtonX + (confirmButtonWidth - textWidth) / 2;
textPosY = confirmButtonY + (confirmButtonHeight - textHeight) / 2;

DrawFormattedText(window, double('确认'), textPosX, textPosY + 40, [0 0 0]);  % 黑色文字
end

% 计算百分比
function percent = calcPercent(x, xStart, xEnd)
percent = round((x - xStart) / (xEnd - xStart) * 100);
end

%绘制弧
function drawArc(window, x1, x2, yPosition)
if x1 == x2
    % 仅显示区间
    lineWidth = 5;
    Screen('DrawLine', window, [0 0 0], x1, yPosition - 20, x1, yPosition + 20, lineWidth);
else
    % 绘制弧
    bracketHeight = 50;
    bracketWidth = abs((x2 - x1) * 2);

    % 确保 bracketWidth 和 bracketHeight 为正值
    if bracketWidth == 0
        bracketWidth = 1;
    end
    if bracketHeight == 0
        bracketHeight = 1;
    end

    rect = [x1 - bracketWidth / 2, yPosition - bracketHeight, x1 + bracketWidth / 2, yPosition + bracketHeight];

    % 检查 rect 的有效性
    if all(rect >= 0) && all(rect([3, 4]) > rect([1, 2]))
        Screen('FillArc', window, [0 0 0], rect, -90, 180);
        widthArc = 8; % Arc width
        rect2 = [x1 - bracketWidth / 2 + widthArc, yPosition - bracketHeight + widthArc, x1 + bracketWidth / 2 - widthArc, yPosition + bracketHeight - widthArc];

        % 检查 rect2 的有效性
        if all(rect2 >= 0) && all(rect2([3, 4]) > rect2([1, 2]))
            Screen('FillArc', window, [128 128 128], rect2, -90, 180);
        end
    end
end
end



function DrawButtonText(window, text, buttonX, buttonY, buttonWidth, buttonHeight, textSize, textColor)
% 设置文本大小
Screen('TextSize', window, textSize);
% 获取文本边界
textBounds = Screen('TextBounds', window, text);
textWidth = textBounds(3) - textBounds(1);
textHeight = textBounds(4) - textBounds(2);
% 计算文本位置，使其在按钮中央
textPosX = buttonX + (buttonWidth - textWidth) /    2;
textPosY = buttonY + (buttonHeight - textHeight) / 2;
% 绘制文本
DrawFormattedText(window, text, textPosX, textPosY, textColor);
end
%%%
