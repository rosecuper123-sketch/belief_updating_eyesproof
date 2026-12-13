function [nores] = noresponse(window, Rect, prob, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold)
% 按钮文本/大小/位置
buttonWidth = 300;
buttonHeight = 150;
textSize = 65;
textColor = [0 0 0]; % 黑色
% 初始化数据记录
nores = zeros(20, 2); % 第一列记录选择，第二列记录反应时间
% 显示无反馈阶段信息页
Screen('TextSize', window, textSize);

% 屏幕像素
[screenX, screenY] = Screen('WindowSize', window);

% 创建老虎机纹理（在循环外创建一次即可）
PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    label_fontsize = 50;              % 左上角机器标签字号
    trial_wid = 150;                  % 左上角线框图标（锁定 3864x4620 比例）
    trial_hei = 179;                  % round(150 * 4620 / 3864) 预计算，避免dummymode下表达式解析异常
    % 紧凑贴合在左上角：文字 + 图片
    label_x = Rect(3)*0.02;
    label_y = Rect(4)*0.05;
    trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];

% 显示初始提示
DrawFormattedText(window, double('投注游戏将分为无反馈阶段与有反馈阶段'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('接下来进行无反馈回合'), 'center', Rect(4) * 0.5, textColor);
DrawFormattedText(window, double('按回车键开始'), 'center', Rect(4) * 0.6, textColor);

% 显示屏幕内容
Screen('Flip', window);

WaitSecs(0.3);
while true
    % 等待按键输入
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('return'))
            break;
        elseif keyCode(KbName('ESCAPE'))
            Screen('Close', PicTexture);
            sca;
            return;
        elseif keyCode(P_key)  % 实验员按P键重新校准
            EyelinkDoTrackerSetup(el);
            KbWait;
        end
    end
    WaitSecs(0.01);
end

% 进行20轮无反馈博弈
for i = 1:20
    
    % ======== 试次事件标记 ========
    Eyelink('Command', 'clear_screen 0');
    Eyelink('Message', sprintf('TRIALID %d', i));
    % ================================
    
    % ======== Gaze-Contingent 注视点锁定（试次前强制注视中央500ms） ========
    fixSuccess = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    if ~fixSuccess
        Eyelink('Message', sprintf('NORES_TRIAL_%d_FIXATION_TIMEOUT', i));
    end
    % =========================================================================
    
    % ===== Phase 1: 试次前基线 (1.0s) =====
    Screen('TextSize', window, textSize);
    ShowCursor('Arrow', window);
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_FIX_ONSET', i));
    WaitSecs(1.0);
    
    % ===== Phase 2: 决策期 =====
    Screen('TextSize', window, textSize);
    % 画老虎机图片
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    % 显示选择提示
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('请选择是否投币:'), 'center', Rect(4) * 0.4, textColor);
    
    % 投币按钮区域
    betBtnX1 = Rect(3) * 0.3 - buttonWidth / 2;
    betBtnY1 = Rect(4) * 0.6 - buttonHeight / 2;
    betBtnX2 = Rect(3) * 0.3 + buttonWidth / 2;
    betBtnY2 = Rect(4) * 0.6 + buttonHeight / 2;
    
    % 不投币按钮区域
    noBetBtnX1 = Rect(3) * 0.7 - buttonWidth / 2;
    noBetBtnY1 = Rect(4) * 0.6 - buttonHeight / 2;
    noBetBtnX2 = Rect(3) * 0.7 + buttonWidth / 2;
    noBetBtnY2 = Rect(4) * 0.6 + buttonHeight / 2;
    
    % 绘制扁平化按钮（灰底黑框黑字）
    % 投币按钮
    Screen('FillRect', window, [128 128 128], [betBtnX1, betBtnY1, betBtnX2, betBtnY2]);
    Screen('FrameRect', window, [0 0 0], [betBtnX1, betBtnY1, betBtnX2, betBtnY2], 3);
    DrawButtonText(window, double('投币'), betBtnX1, betBtnY1 + 30, buttonWidth, buttonHeight, textSize, [0 0 0]);

    % 不投币按钮
    Screen('FillRect', window, [128 128 128], [noBetBtnX1, noBetBtnY1, noBetBtnX2, noBetBtnY2]);
    Screen('FrameRect', window, [0 0 0], [noBetBtnX1, noBetBtnY1, noBetBtnX2, noBetBtnY2], 3);
    DrawButtonText(window, double('不投币'), noBetBtnX1, noBetBtnY1 + 30, buttonWidth, buttonHeight, textSize, [0 0 0]);

    % 显示机器信息（小字号，紧凑左上角）
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);

    % Flip并打标
    Screen('Flip', window);
    Eyelink('Message', 'STIMULUS_ONSET');  % 升级标记
    
    startTime = GetSecs;
    clicked = false;

    % ===== Host PC UI 绘制：决策按钮线框 =====
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(betBtnX1), round(betBtnY1), round(betBtnX2), round(betBtnY2));
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(noBetBtnX1), round(noBetBtnY1), round(noBetBtnX2), round(noBetBtnY2));
    % ===========================================

    % 等待用户点击
    while ~clicked
        [x, y, buttons] = GetMouse;
        if buttons(1)
            if x >= betBtnX1 && x <= betBtnX2 && y >= betBtnY1 && y <= betBtnY2
                % 选择投币
                HideCursor;
                nores(i, 1) = 1;
                nores(i, 2) = GetSecs - startTime;
                clicked = true;
                Eyelink('Message', 'RESPONSE_MADE');
            elseif x >= noBetBtnX1 && x <= noBetBtnX2 && y >= noBetBtnY1 && y <= noBetBtnY2
                % 选择不投币
                HideCursor;
                nores(i, 1) = 0;
                nores(i, 2) = GetSecs - startTime;
                clicked = true;
                Eyelink('Message', 'RESPONSE_MADE');
            end
        end
        % 检查是否按下退出键
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            Screen('Close', PicTexture);
            sca;
            return;
        elseif keyCode(P_key)  % 实验员按P键重新校准
            EyelinkDoTrackerSetup(el);
            KbWait;
        end
        WaitSecs(0.01);
    end
    
    % ===== Phase 3: 按键反馈显示 (1.0s) =====
    Screen('TextSize', window, textSize);
    if nores(i, 1) == 1
        DrawFormattedText(window, double('你选择了投币'), 'center', Rect(4) * 0.4, textColor);
    else
        DrawFormattedText(window, double('你选择了不投币'), 'center', Rect(4) * 0.4, textColor);
    end
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_RESP_%d', i, nores(i, 1)));
    WaitSecs(1.0);
    
    % ===== Phase 4: 恢复期 ITI (1.0s) =====
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_ITI_ONSET', i));
    WaitSecs(1.0);

end

Screen('Close', PicTexture);
end

function DrawButtonText(window, text, buttonX, buttonY, buttonWidth, buttonHeight, textSize, textColor)
% 设置文本大小
Screen('TextSize', window, textSize);
% 获取文本边界
textBounds = Screen('TextBounds', window, text);
textWidth = textBounds(3) - textBounds(1);
textHeight = textBounds(4) - textBounds(2);
% 计算文本位置，使其在按钮中央
textPosX = buttonX + (buttonWidth - textWidth) / 2;
textPosY = buttonY + (buttonHeight - textHeight) / 2;
% 绘制文本
DrawFormattedText(window, text, textPosX, textPosY, textColor);
end
