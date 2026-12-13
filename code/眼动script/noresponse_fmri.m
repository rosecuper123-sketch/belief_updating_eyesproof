function [nores] = noresponse_fmri(window, Rect, prob, selectedButton, imgRGBA, scannerStartTime)
% fMRI 适配版的无反馈探测阶段 (固定间隔版)
% 新增参数:
% scannerStartTime: 收到核磁第一个 Pulse 的绝对时间戳 (GetSecs)

% ==========================================
% 1. 初始化与设置
% ==========================================
numTrials = 20; % 探测阶段通常为 20 次
nores = zeros(numTrials, 2); % 记录: 1=选择(1投币/0不投), 2=RT

% UI 参数设置
buttonWidth = 300;
buttonHeight = 150;
textSize = 65;
textColor = [0 0 0]; % 黑色
Screen('TextSize', window, textSize);

% 老虎机图片位置
trial_wid = 296;
trial_hei = 200;
trial_pos = [Rect(3)*0.1, Rect(4)*0.17, Rect(3)*0.1+trial_wid, Rect(4)*0.17+trial_hei];

% 加载背景与老虎机纹理
themes = imread('themes.png');
[screenX, screenY] = Screen('WindowSize', window);
texture = Screen('MakeTexture', window, themes);
PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

% 定义核磁按键盒对应的键盘按键 (需与 response_fmri.m 保持一致)
leftKey = KbName('1!'); 
rightKey = KbName('2@');
escapeKey = KbName('ESCAPE');

% ------------------------------------------
% 时间参数设定 (固定时长，节省扫描时间)
% ------------------------------------------
decisionDuration = 2.0; % 决策期时长
confirmDuration = 1.0;  % 确认反馈时长 (显示"你选择了...")
itiDuration = 1.5;      % 固定的试次间隔时长 (十字注视点)
trialTotalTime = decisionDuration + confirmDuration + itiDuration; % 单试次总长 4.5s

% ==========================================
% 2. 试次循环 (基于绝对时间的固定间隔逻辑)
% ==========================================
for i = 1:numTrials
    
    % --- 计算本试次的绝对时间点 ---
    % 第 i 个试次的开始时间 = 扫描起始时间 + 前面 i-1 个试次消耗的总时间
    targetStimOnset = scannerStartTime + (i - 1) * trialTotalTime;
    
    decisionEndTime = targetStimOnset + decisionDuration;
    confirmEndTime = decisionEndTime + confirmDuration;
    itiEndTime = confirmEndTime + itiDuration;

    % 如果时间没到目标 Onset，强制等待对齐
    while GetSecs < targetStimOnset
    end

    % ----------------------------------------------------
    % 阶段 A：决策期 (固定 2.0 秒)
    % ----------------------------------------------------
    Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    DrawButton(window, double('投币'), Rect(3)*0.3, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
    DrawButton(window, double('不投币'), Rect(3)*0.7, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
    
    stimOnset = Screen('Flip', window);
    clicked = false;
    choiceText = '未作答'; % 默认文本
    
    while GetSecs < decisionEndTime
        [keyIsDown, secs, keyCode] = KbCheck;
        
        if keyIsDown && ~clicked
            if keyCode(leftKey)
                nores(i, 1) = 1;
                nores(i, 2) = secs - stimOnset;
                choiceText = '你选择了 投币';
                clicked = true;
            elseif keyCode(rightKey)
                nores(i, 1) = 0;
                nores(i, 2) = secs - stimOnset;
                choiceText = '你选择了 不投币';
                clicked = true;
            elseif keyCode(escapeKey)
                sca; return;
            end
            
            % 视觉反馈：按钮变灰
            if clicked
                Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
                Screen('DrawTexture', window, PicTexture, [], trial_pos);
                if nores(i, 1) == 1
                    DrawButton(window, double('投币'), Rect(3)*0.3, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, [150 150 150]);
                    DrawButton(window, double('不投币'), Rect(3)*0.7, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
                else
                    DrawButton(window, double('投币'), Rect(3)*0.3, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
                    DrawButton(window, double('不投币'), Rect(3)*0.7, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, [150 150 150]);
                end
                Screen('Flip', window);
            end
        end
    end
    
    if ~clicked
        nores(i, 1) = NaN;
        nores(i, 2) = NaN;
    end

    % ----------------------------------------------------
    % 阶段 B：确认反馈期 (固定 1.0 秒)
    % ----------------------------------------------------
    Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    DrawFormattedText(window, double(choiceText), 'center', Rect(4) * 0.4, textColor);
    Screen('Flip', window);
    
    while GetSecs < confirmEndTime
    end

    % ----------------------------------------------------
    % 阶段 C：固定 ITI 间隔 (固定 1.5 秒)
    % ----------------------------------------------------
    Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
    DrawFormattedText(window, '+', 'center', 'center', textColor);
    Screen('Flip', window);
    
    while GetSecs < itiEndTime
    end

end

% ==========================================
% 3. 内存清理与返回
% ==========================================
Screen('Close', texture);
Screen('Close', PicTexture);

end

% =========================================================================
% 依赖的子函数
% =========================================================================

function DrawButton(window, text, centerX, centerY, width, height, textSize, textColor)
    Screen('TextSize', window, textSize);
    Screen('FillRect', window, [220 220 220], [centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2]);
    Screen('FrameRect', window, [0 0 0], [centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2], 3);
    DrawButtonText(window, text, centerX - width / 2, centerY - height / 2, width, height, textSize, textColor);
end

function DrawButtonText(window, text, buttonX, buttonY, buttonWidth, buttonHeight, textSize, textColor)
    Screen('TextSize', window, textSize);
    textBounds = Screen('TextBounds', window, text);
    textWidth = textBounds(3) - textBounds(1);
    textHeight = textBounds(4) - textBounds(2);
    textPosX = buttonX + (buttonWidth - textWidth) / 2;
    textPosY = buttonY + (buttonHeight - textHeight) / 2 + 30;
    DrawFormattedText(window, text, textPosX, textPosY, textColor);
end