function [nores] = noresponse(window, Rect, prob, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold)

buttonWidth = 300;
buttonHeight = 150;
textSize = 65;
textColor = [0 0 0];

nores = zeros(20, 2);

Screen('TextStyle', window, 0);
Screen('TextSize', window, textSize);

[screenX, screenY] = Screen('WindowSize', window);

PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
label_fontsize = 40;
trial_wid = 150;
trial_hei = 179;
label_x = Rect(3)*0.02;
label_y = Rect(4)*0.02;
trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];

DrawFormattedText(window, double('投注游戏将分为无反馈阶段与有反馈阶段'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('接下来进行无反馈回合'), 'center', Rect(4) * 0.5, textColor);
DrawFormattedText(window, double('按回车键开始'), 'center', Rect(4) * 0.6, textColor);

Screen('Flip', window);

while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('return'))
            break;
        elseif keyCode(KbName('ESCAPE'))
            Screen('Close', PicTexture);
            sca;
            return;
        elseif keyCode(P_key)
            EyelinkDoTrackerSetup(el);
            KbWait;
        end
    end
end

Eyelink('StartRecording');
WaitSecs(0.1);

for i = 1:20
    try
        Eyelink('Message', sprintf('TRIALID %d', i));

        fixSuccess = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
        if ~fixSuccess
            Eyelink('Message', sprintf('NORES_TRIAL_%d_FIXATION_TIMEOUT', i));
        end

        ShowCursor('Arrow', window);
        DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
        Screen('Flip', window);
        Eyelink('Message', sprintf('NORES_TRIAL_%d_FIX_ONSET', i));
        WaitSecs(1.0);

        Screen('DrawTexture', window, PicTexture, [], trial_pos);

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

        Screen('Flip', window);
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
                Screen('Close', PicTexture);
                sca;
                return;
            elseif keyCode(P_key)
                EyelinkDoTrackerSetup(el);
                KbWait;
            end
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

        Screen('Flip', window);
        Eyelink('Message', sprintf('NORES_TRIAL_%d_RESP_%d', i, nores(i, 1)));
        WaitSecs(1.0);

        DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
        Screen('Flip', window);
        Eyelink('Message', sprintf('NORES_TRIAL_%d_ITI_ONSET', i));
        WaitSecs(1.0);

    catch ME
        fprintf('!!! [NORESPONSE] trial %d 崩溃！错误: %s\n', i, ME.message);
        fprintf('!!! [NORESPONSE] 崩溃位置: %s 第%d行\n', ME.stack(1).name, ME.stack(1).line);
        Screen('Close', PicTexture);
        Eyelink('StopRecording');
        sca;
        rethrow(ME);
    end
end

Eyelink('StopRecording');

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
