function [nores] = noresponse(window, Rect, prob, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, global_trial_start, block_index, block_phase, nRound)
% global_trial_start/block_index/block_phase/nRound: 全局唯一试次编号与区块元信息
% 按钮文本/大小/位置
buttonWidth = 300;
buttonHeight = 150;
textSize = 45;
textColor = [0 0 0]; % 黑色
% 初始化数据记录
nores = zeros(nRound, 2); % 第一列记录选择，第二列记录反应时间
% 显示无反馈阶段信息页
Screen('TextSize', window, textSize);

% 屏幕像素
[screenX, screenY] = Screen('WindowSize', window);

% 创建老虎机纹理（在循环外创建一次即可）
PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    label_fontsize = 35;             % 左上角机器标签字号
    trial_wid = 150;                  % 左上角线框图标
    trial_hei = 179;
    label_x = Rect(3)*0.02;
    label_y = 90;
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
            % ===== Display PC Reclaim (P0) =====
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
            % ===================================
        end
    end
    WaitSecs(0.01);
end

i = 1;
while i <= nRound
    tid = global_trial_start + i - 1;
    
    Eyelink('StartRecording');
    WaitSecs(0.1);
    Eyelink('Message', sprintf('TRIALID %d', tid));
    Eyelink('Message', sprintf('BLOCK_INDEX %d', block_index));
    Eyelink('Message', sprintf('BLOCK_PHASE %s', upper(block_phase)));
    Eyelink('Message', sprintf('TRIAL_IN_BLOCK %d', i));
    
    Eyelink('Command', 'clear_screen 0');
    fixBoxHalf = fixeyelength / 2;
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(xcenter - fixBoxHalf), round(ycenter - fixBoxHalf), ...
        round(xcenter + fixBoxHalf), round(ycenter + fixBoxHalf));
    
    [fixSuccess, recalibrated] = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    if recalibrated
        Eyelink('Message', sprintf('NORES_TRIAL_%d_RECALIBRATED', tid));
        Eyelink('StopRecording');
        continue;
    end
    if ~fixSuccess
        Eyelink('Message', sprintf('NORES_TRIAL_%d_FIXATION_TIMEOUT', tid));
    end
    
    Screen('TextSize', window, textSize);
    SetMouse(xcenter, ycenter, window);
    ShowCursor('Arrow', window);
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', 'SYNCTIME_FIX');
    Eyelink('Message', sprintf('NORES_TRIAL_%d_FIX_ONSET', tid));
    WaitSecs(1.0);
    
    Screen('TextSize', window, textSize);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('请选择是否投币:'), 'center', Rect(4) * 0.4, textColor);
    
    betBtnX1 = Rect(3) * 0.3 - buttonWidth / 2;
    betBtnY1 = Rect(4) * 0.6 - buttonHeight / 2;
    betBtnX2 = Rect(3) * 0.3 + buttonWidth / 2;
    betBtnY2 = Rect(4) * 0.6 + buttonHeight / 2;
    
    noBetBtnX1 = Rect(3) * 0.7 - buttonWidth / 2;
    noBetBtnY1 = Rect(4) * 0.6 - buttonHeight / 2;
    noBetBtnX2 = Rect(3) * 0.7 + buttonWidth / 2;
    noBetBtnY2 = Rect(4) * 0.6 + buttonHeight / 2;
    
    Screen('FillRect', window, [128 128 128], [betBtnX1, betBtnY1, betBtnX2, betBtnY2]);
    Screen('FrameRect', window, [0 0 0], [betBtnX1, betBtnY1, betBtnX2, betBtnY2], 3);
    DrawButtonText(window, double('投币'), betBtnX1, betBtnY1 + 30, buttonWidth, buttonHeight, textSize, [0 0 0]);
    Screen('FillRect', window, [128 128 128], [noBetBtnX1, noBetBtnY1, noBetBtnX2, noBetBtnY2]);
    Screen('FrameRect', window, [0 0 0], [noBetBtnX1, noBetBtnY1, noBetBtnX2, noBetBtnY2], 3);
    DrawButtonText(window, double('不投币'), noBetBtnX1, noBetBtnY1 + 30, buttonWidth, buttonHeight, textSize, [0 0 0]);

    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);

    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', 'SYNCTIME');
    Eyelink('Message', 'STIMULUS_ONSET');
    
    startTime = GetSecs;
    clicked = false;

    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(betBtnX1), round(betBtnY1), round(betBtnX2), round(betBtnY2));
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(noBetBtnX1), round(noBetBtnY1), round(noBetBtnX2), round(noBetBtnY2));

    while ~clicked
        [x, y, buttons] = GetMouse;
        if buttons(1)
            if x >= betBtnX1 && x <= betBtnX2 && y >= betBtnY1 && y <= betBtnY2
                HideCursor;
                nores(i, 1) = 1;
                nores(i, 2) = GetSecs - startTime;
                clicked = true;
                Eyelink('Message', 'RESPONSE_MADE');
            elseif x >= noBetBtnX1 && x <= noBetBtnX2 && y >= noBetBtnY1 && y <= noBetBtnY2
                HideCursor;
                nores(i, 1) = 0;
                nores(i, 2) = GetSecs - startTime;
                clicked = true;
                Eyelink('Message', 'RESPONSE_MADE');
            end
        end
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            Eyelink('Message', 'TRIAL_RESULT 0');
            WaitSecs(0.1);
            Eyelink('StopRecording');
            Screen('Close', PicTexture);
            sca;
            return;
        elseif keyCode(P_key)
            EyelinkDoTrackerSetup(el);
            KbWait;
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
        end
        WaitSecs(0.01);
    end
    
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
    
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_RESP_%d', tid, nores(i, 1)));
    WaitSecs(1.0);
    
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_ITI_ONSET', tid));
    Eyelink('Message', 'TRIAL_RESULT 0');
    iti_duration = 2.5 + rand() * 1.5;
    WaitSecs(iti_duration);
    
    WaitSecs(0.1);
    Eyelink('StopRecording');

    i = i + 1;
end

Screen('Close', PicTexture);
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
