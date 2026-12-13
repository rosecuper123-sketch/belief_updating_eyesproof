function [haveres, totalScore] = response(window, Rect, prob_real, round, prob_fake, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold)

% 初始化总分
totalScore = 100;

% 初始化数据记录
haveres = zeros(round, 4); % 第一列记录选择，第二列记录反应时间，第三列记录对手的策略，第四列记录得分

% 生成对手的策略随机序列
opponentActions = generateOpponentActions(prob_real, round);

% 按钮文本/大小/位置
buttonWidth = 300;
buttonHeight = 150;
textSize = 65;
textColor = [0 0 0]; % 黑色
Screen('TextSize', window, textSize);

% 屏幕像素
[screenX, screenY] = Screen('WindowSize', window);

% 创建老虎机纹理
PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

DrawFormattedText(window, double('接下来进行有反馈的回合'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('按空格键开始'), 'center', Rect(4) * 0.5, textColor);

    label_fontsize = 40;              % 左上角机器标签字号
    trial_wid = 150;                  % 左上角线框图标（锁定 3864x4620 比例）
    trial_hei = round(trial_wid * 4620 / 3864);
    % 紧凑贴合在左上角：文字 + 图片
    label_x = Rect(3)*0.02;
    label_y = Rect(4)*0.02;
    trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];
    % 显示机器信息（小字号，紧凑左上角）
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
Screen('DrawTexture', window, PicTexture, [], trial_pos);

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

% ======== Start Recording (for entire response block) ========
Eyelink('StartRecording');
WaitSecs(0.1);  % 确保Host PC稳定写入
% ================================================================

% 进行round轮博弈
for i = 1:round
    
    % ======== 试次事件标记 ========
    Eyelink('Message', sprintf('TRIALID %d', i));
    % ================================
    
    % ======== Gaze-Contingent 注视点锁定（试次前强制注视中央500ms） ========
    WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    % =========================================================================

    % ===== Phase 1: 试次前基线 (1.0s) =====
    ShowCursor('Arrow', window);
    % 只画一个黑色 '+' 号在屏幕中央
    DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    Eyelink('Message', sprintf('RES_TRIAL_%d_FIX_ONSET', i));
    WaitSecs(1.0);
    
    % ===== Phase 2: 决策期 (等待鼠标点击) =====
    ShowCursor('Arrow', window);
    
    % 画老虎机图片
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    % 显示总分
    DrawFormattedText(window, [double('总代币数：'), double(num2str(totalScore))], 2 * Rect(3) / 3, Rect(4)/5, textColor);
    % 显示机器信息
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);

    % 显示选择提示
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
        if any(buttons)
            if x >= betBtnX1 && x <= betBtnX2 && y >= betBtnY1 && y <= betBtnY2
                % 选择投币
                haveres(i, 1) = 1;
                haveres(i, 2) = GetSecs - startTime;
                clicked = true;
                Eyelink('Message', 'RESPONSE_MADE');
            elseif x >= noBetBtnX1 && x <= noBetBtnX2 && y >= noBetBtnY1 && y <= noBetBtnY2
                % 选择不投币
                haveres(i, 1) = 0;
                haveres(i, 2) = GetSecs - startTime;
                clicked = true;
                Eyelink('Message', 'RESPONSE_MADE');
            end
        end

        % 检查是否按下退出键
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            sca;
            return;
        elseif keyCode(P_key)  % 实验员按P键重新校准
            EyelinkDoTrackerSetup(el);
            KbWait;
        end
    end

    % 获取对手的策略
    opponentChoice = opponentActions(i);
    haveres(i, 3) = opponentChoice;

    % 计算得分并更新总分
    if (haveres(i, 1) == 1) && (opponentChoice == 1)
        % 双方投币中奖
        score = 1;
    elseif (haveres(i, 1) == 1) && (opponentChoice == 0)
        % 我投币，未中奖
        score = -1;
    elseif (haveres(i, 1) == 0) && (opponentChoice == 1)
        % 我不投币，但机器中奖
        score = 0;
    else
        % 双方不投币
        score = 0;
    end

    % 记录得分
    haveres(i, 4) = score;
    totalScore = totalScore + score;

    % 将动作编码转换为字符串
    myActionString = actionToString(haveres(i, 1));

    % 根据得分确定文字描述
    if score >= 0
        scoreDescription = '获得';
    else
        scoreDescription = '失去';
    end

    % ===== Phase 3: 期待期 Expectancy (0.5s) =====
    HideCursor;
    % 清空按钮，只显示 '+' 和老虎机图片
    DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    
    Screen('Flip', window);
    Eyelink('Message', sprintf('RES_TRIAL_%d_EXPECTANCY_ONSET', i));
    WaitSecs(0.5);
    
    % ===== Phase 4: 反馈期 Feedback (2.0s) =====
    % 构建反馈文字（全部使用黑色 [0 0 0]）
    if score == 1
        line1 = [double('你选择'), double(myActionString)];
        line2 = [double('开奖结果为中奖')];
        line3 = [double('你'), double(scoreDescription), double(num2str(abs(score))), double('枚代币')];
    elseif (score == 0) && (opponentChoice == 1)
        line1 = [double('你选择'), double(myActionString)];
        line2 = [double('开奖结果为中奖')];
        line3 = [double('你'), double(scoreDescription), double(num2str(abs(score))), double('枚代币')];
    elseif (score == 0) && (opponentChoice == 0)
        line1 = [double('你选择'), double(myActionString)];
        line2 = [double('开奖结果为未中奖')];
        line3 = [double('你'), double(scoreDescription), double(num2str(abs(score))), double('枚代币')];
    elseif score == -1
        line1 = [double('你选择'), double(myActionString)];
        line2 = [double('开奖结果为未中奖')];
        line3 = [double('你'), double(scoreDescription), double(num2str(abs(score))), double('枚代币')];
    end

    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    % 显示反馈文字（全部黑色 [0 0 0]）
    DrawFormattedText(window, line1, 'center', Rect(4) * 0.4, textColor);
    DrawFormattedText(window, line2, 'center', Rect(4) * 0.45, textColor);
    DrawFormattedText(window, line3, 'center', Rect(4) * 0.5, textColor);

    DrawFormattedText(window, [double('总代币数：'), double(num2str(totalScore))], 2 * Rect(3) / 3, Rect(4)/5, textColor);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    
    Screen('Flip', window);
    Eyelink('Message', sprintf('RES_TRIAL_%d_FB_ONSET_SCORE_%d', i, score));
    WaitSecs(2.0);
    
    % ===== Phase 5: 生理恢复期 Washout / ITI (1.5s) =====
    % 清空文字，只画 '+' 号
    DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    Eyelink('Message', sprintf('RES_TRIAL_%d_ITI_ONSET', i));
    WaitSecs(1.5);
    
end

% ======== Stop Recording ========
Eyelink('StopRecording');
% ================================

% 显示本轮结束
Screen('DrawTexture', window, PicTexture, [], trial_pos);
DrawFormattedText(window, double('本轮投币结束'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('按空格键进入下一步'), 'center', Rect(4) * 0.5, textColor);
Screen('TextSize', window, label_fontsize);
DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
Screen('TextSize', window, textSize);
Screen('DrawTexture', window, PicTexture, [], trial_pos);
Screen('Close', PicTexture);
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
end

function DrawButton(window, text, centerX, centerY, width, height, textSize, textColor)
% 绘制扁平化按钮（灰底黑框）
Screen('TextSize', window, textSize);
Screen('FillRect', window, [128 128 128], [centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2]);
Screen('FrameRect', window, [0 0 0], [centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2], 3);
DrawButtonText(window, text, centerX - width / 2, centerY - height / 2, width, height, textSize, textColor);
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
textPosY = buttonY + (buttonHeight - textHeight) / 2 + 30;
% 绘制文本
DrawFormattedText(window, text, textPosX, textPosY, textColor);
end

function actionString = actionToString(action)
% 将动作编码转换为字符串
if action == 1
    actionString = '投注';
else
    actionString = '不投注';
end
end

function actions = generateOpponentActions(prob, round)
% 生成对手的策略随机序列
actions = zeros(1, round); % 预分配内存
numOnes = 0.2 * prob; % 每个块中1的数量
idx = 1; % 索引

for i = 1:(round / 20)
    % 生成当前块
    block = [ones(1, numOnes), zeros(1, 20 - numOnes)];
    % 随机打乱顺序
    block = block(randperm(20));
    % 将block复制到actions中
    actions(idx:idx + 19) = block;
    % 更新索引
    idx = idx + 20;
end
end
