function [haveres, totalScore] = response_fmri(window, Rect, prob_real, round, prob_fake, selectedButton, imgRGBA, scannerStartTime, timingTable)
% fMRI 适配版的有反馈学习阶段
% 新增参数:
% scannerStartTime: 核磁收到第一个 Pulse 的绝对时间戳 (GetSecs)
% timingTable: 由 OptimizeX 序列生成的时间表 (包含 StimOnset, JitterUsed)

% ==========================================
% 1. 初始化与设置
% ==========================================
totalScore = 100; % 初始化总分
haveres = zeros(round, 4); % 列说明: 1=选择, 2=RT, 3=对手策略, 4=本轮得分

% 生成对手策略 (调用你已有的外部函数)
opponentActions = generateOpponentActions(prob_real, round);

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

% 定义核磁按键盒对应的键盘按键 (假设左键是1，右键是2)
% [需要你确认/修改]: 请根据你们中心核磁按键盒的实际映射修改
leftKey = KbName('1!'); 
rightKey = KbName('2@');
escapeKey = KbName('ESCAPE');

% ==========================================
% 2. 试次循环 (时间驱动逻辑)
% ==========================================
for i = 1:round
    
    % --- 精确计算本试次的 3 个关键绝对时间点 ---
    % 刺激出现的目标时间 (Pulse发生后的绝对时间)
    targetStimOnset = scannerStartTime + timingTable.StimOnset(i);
    % 决策期结束时间 (固定2秒)
    decisionEndTime = targetStimOnset + 2.0; 
    % Jitter期(期待期)结束时间 = 决策期结束 + 本试次的优化抖动时间
    isiEndTime = decisionEndTime + timingTable.JitterUsed(i); 
    % 反馈期结束时间 (固定2秒)
    feedbackEndTime = isiEndTime + 2.0; 

    % 如果时间没到目标 Onset，就强制等待 (确保上一个ITI结束与本次对齐)
    while GetSecs < targetStimOnset
    end

    % ----------------------------------------------------
    % 阶段 A：刺激呈现与决策期 (固定 2.0 秒)
    % ----------------------------------------------------
    % 绘制背景与老虎机
    Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    % 绘制初始按钮
    DrawButton(window, double('投币'), Rect(3)*0.3, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
    DrawButton(window, double('不投币'), Rect(3)*0.7, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
    
    % 翻转屏幕并记录真实 Onset
    stimOnset = Screen('Flip', window);
    clicked = false; % 本轮按键标记
    
    % 进入 2.0 秒的固定监听窗口
    while GetSecs < decisionEndTime
        [keyIsDown, secs, keyCode] = KbCheck;
        
        if keyIsDown && ~clicked
            % 按下左键(投币)
            if keyCode(leftKey)
                haveres(i, 1) = 1; 
                haveres(i, 2) = secs - stimOnset;
                clicked = true;
            % 按下右键(不投币)
            elseif keyCode(rightKey)
                haveres(i, 1) = 0; 
                haveres(i, 2) = secs - stimOnset;
                clicked = true;
            % 按下退出键
            elseif keyCode(escapeKey)
                sca; return;
            end
            
            % 按键后的视觉反馈(在不跳出循环的前提下变灰按钮，告知被试已成功按下)
            if clicked
                Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
                Screen('DrawTexture', window, PicTexture, [], trial_pos);
                if haveres(i, 1) == 1
                    DrawButton(window, double('投币'), Rect(3)*0.3, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, [150 150 150]); % 变灰
                    DrawButton(window, double('不投币'), Rect(3)*0.7, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
                else
                    DrawButton(window, double('投币'), Rect(3)*0.3, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, textColor);
                    DrawButton(window, double('不投币'), Rect(3)*0.7, Rect(4)*0.6, buttonWidth, buttonHeight, textSize, [150 150 150]); % 变灰
                end
                Screen('Flip', window);
            end
        end
    end
    
    % 如果 2.0 秒结束了被试还没按，记为漏报
    if ~clicked
        haveres(i, 1) = NaN;
        haveres(i, 2) = NaN;
    end

    % ----------------------------------------------------
    % 阶段 B：Jitter 期待期 (OptimizeX 导出的变长 ISI)
    % ----------------------------------------------------
    % 呈现注视点，消除视觉刺激，捕捉脑部网络重组与冲突监控信号
    Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    DrawFormattedText(window, '+', 'center', 'center', textColor);
    Screen('Flip', window);
    
    % 死循环等待直至 Jitter 时间结束
    while GetSecs < isiEndTime
    end

    % ----------------------------------------------------
    % 阶段 C：结果反馈期 (固定 2.0 秒)
    % ----------------------------------------------------
    line2Color = textColor; % 默认颜色
    
    if isnan(haveres(i, 1))
        % 未作答处理
        line1 = double('你未在规定时间内作出选择');
        line2 = double('');
        line3 = double('本轮无效');
        haveres(i, 4) = 0; % 得分记0
    else
        % 获取对手选择
        opponentChoice = opponentActions(i);
        haveres(i, 3) = opponentChoice;
        
        % ==============================================
        % [需要你确认/修改]: 这里插入你原始的计分规则 (if...else)
        % 示例逻辑：假设 1是投币，0是不投。
        % ==============================================
        roundScore = 0; % 本轮初始分
        if haveres(i, 1) == 1 && opponentChoice == 1
            line1 = double('对手选择了投币');
            roundScore = 10; 
            line2 = double('+10 代币');
            line2Color = [0 150 0]; % 绿色
        elseif haveres(i, 1) == 1 && opponentChoice == 0
            line1 = double('对手选择了不投币');
            roundScore = -10;
            line2 = double('-10 代币');
            line2Color = [200 0 0]; % 红色
        elseif haveres(i, 1) == 0 
            line1 = double('你选择了不投币');
            roundScore = 0;
            line2 = double('+0 代币');
        end
        % ==============================================
        
        totalScore = totalScore + roundScore;
        haveres(i, 4) = roundScore;
        line3 = double('');
    end
    
    % 绘制反馈画面
    Screen('DrawTexture', window, texture, [], [0,0,screenX,screenY]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    DrawFormattedText(window, line1, 'center', Rect(4) * 0.4, textColor);
    DrawFormattedText(window, line2, 'center', Rect(4) * 0.45, line2Color);
    DrawFormattedText(window, line3, 'center', Rect(4) * 0.5, textColor);
    DrawFormattedText(window, [double('总代币数：'), double(num2str(totalScore))], 2 * Rect(3) / 3, Rect(4)/5, textColor);
    
    % 翻转屏幕展示反馈
    Screen('Flip', window);
    
    % 强制展示 2.0 秒
    while GetSecs < feedbackEndTime
    end

end

% ==========================================
% 3. 内存清理与返回
% ==========================================
Screen('Close', texture); 
Screen('Close', PicTexture); 

end

% =========================================================================
% 依赖的子函数 (请将这些函数附在同一文件末尾，或确保它们在同目录下)
% =========================================================================

function DrawButton(window, text, centerX, centerY, width, height, textSize, textColor)
    % 绘制按钮背景与文字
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