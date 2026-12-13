function [nores] = noresponse(window, Rect, prob, selectedButton, imgRGBA)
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
trial_wid = 280;
trial_hei = round(trial_wid * 4620 / 3864);
[Rect(3), Rect(4)] = Screen('WindowSize', window);
trial_pos = [Rect(3)*0.1, Rect(4)*0.17, Rect(3)*0.1+trial_wid, Rect(4)*0.17+trial_hei];

% 显示初始提示
DrawFormattedText(window, double('投注游戏将分为无反馈阶段与有反馈阶段'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('接下来进行无反馈回合'), 'center', Rect(4) * 0.5, textColor);
DrawFormattedText(window, double('按回车键开始'), 'center', Rect(4) * 0.6, textColor);

% 显示屏幕内容
Screen('Flip', window);

while true
    % 等待按键输入
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('return'))
            break;
        elseif keyCode(KbName('ESCAPE'))
            sca;
            return;
        end
    end
end

% 进行20轮无反馈博弈
for i = 1:20
    
    % ===== Phase 1: 试次前基线 (1.0s) =====
    ShowCursor('Arrow', window);
    % 只画一个黑色 '+' 号在屏幕中央
    DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_FIX_ONSET', i));
    WaitSecs(1.0);
    
    % ===== Phase 2: 决策期 =====
    % 画老虎机图片
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    % 显示选择提示
    DrawFormattedText(window, double('请选择是否投币:'), 'center', Rect(4) * 0.4, textColor);
    
    % 绘制扁平化按钮（灰底黑框黑字）
    % 投币按钮
    Screen('FillRect', window, [128 128 128], [Rect(3) * 0.3 - buttonWidth / 2, Rect(4) * 0.6 - buttonHeight / 2, Rect(3) * 0.3 + buttonWidth / 2, Rect(4) * 0.6 + buttonHeight / 2]);
    Screen('FrameRect', window, [0 0 0], [Rect(3) * 0.3 - buttonWidth / 2, Rect(4) * 0.6 - buttonHeight / 2, Rect(3) * 0.3 + buttonWidth / 2, Rect(4) * 0.6 + buttonHeight / 2], 3);
    DrawButtonText(window, double('投币'), Rect(3) * 0.3 - buttonWidth / 2, Rect(4) * 0.6 - buttonHeight / 2 + 30, buttonWidth, buttonHeight, textSize, [0 0 0]);

    % 不投币按钮
    Screen('FillRect', window, [128 128 128], [Rect(3) * 0.7 - buttonWidth / 2, Rect(4) * 0.6 - buttonHeight / 2, Rect(3) * 0.7 + buttonWidth / 2, Rect(4) * 0.6 + buttonHeight / 2]);
    Screen('FrameRect', window, [0 0 0], [Rect(3) * 0.7 - buttonWidth / 2, Rect(4) * 0.6 - buttonHeight / 2, Rect(3) * 0.7 + buttonWidth / 2, Rect(4) * 0.6 + buttonHeight / 2], 3);
    DrawButtonText(window, double('不投币'), Rect(3) * 0.7 - buttonWidth / 2, Rect(4) * 0.6 - buttonHeight / 2 + 30, buttonWidth, buttonHeight, textSize, [0 0 0]);

    % 显示机器信息
    DrawFormattedText(window, double('你选择的抽奖机:'), Rect(3) * 0.1, Rect(4) * 0.15, textColor);

    % Flip并打标
    Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_STIM_ONSET', i));
    
    startTime = GetSecs;
    clicked = false;

    % 等待用户点击
    while ~clicked
        [x, y, buttons] = GetMouse;
        if buttons(1)
            if x >= Rect(3) * 0.3 - buttonWidth / 2 && x <= Rect(3) * 0.3 + buttonWidth / 2 && y >= Rect(4) * 0.6 - buttonHeight / 2 && y <= Rect(4) * 0.6 + buttonHeight / 2
                % 选择投币
                HideCursor;
                nores(i, 1) = 1;
                nores(i, 2) = GetSecs - startTime;
                clicked = true;
            elseif x >= Rect(3) * 0.7 - buttonWidth / 2 && x <= Rect(3) * 0.7 + buttonWidth / 2 && y >= Rect(4) * 0.6 - buttonHeight / 2 && y <= Rect(4) * 0.6 + buttonHeight / 2
                % 选择不投币
                HideCursor;
                nores(i, 1) = 0;
                nores(i, 2) = GetSecs - startTime;
                clicked = true;
            end
        end
        % 检查是否按下退出键
        [~, ~, keyCode] = KbCheck;
        if keyCode(KbName('ESCAPE'))
            sca;
            return;
        end
    end
    
    % ===== Phase 3: 按键反馈显示 (1.0s) =====
    % 显示被试选择结果
    if nores(i, 1) == 1
        DrawFormattedText(window, double('你选择了投币'), 'center', Rect(4) * 0.4, textColor);
    else
        DrawFormattedText(window, double('你选择了不投币'), 'center', Rect(4) * 0.4, textColor);
    end
    DrawFormattedText(window, double('你选择的抽奖机:'), Rect(3) * 0.1, Rect(4) * 0.15, textColor);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    
    Screen('Flip', window);
    Eyelink('Message', sprintf('NORES_TRIAL_%d_RESP_%d', i, nores(i, 1)));
    WaitSecs(1.0);
    
    % ===== Phase 4: 恢复期 ITI (1.0s) =====
    % 只画 '+' 号
    DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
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
