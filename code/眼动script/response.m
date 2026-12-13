function [haveres, totalScore] = response(window, Rect, prob_real, nRound, prob_fake, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold)

totalScore = 100;
haveres = zeros(nRound, 4);

opponentActions = generateOpponentActions(prob_real, nRound);

buttonWidth = 300;
buttonHeight = 150;
textSize = 65;
textColor = [0 0 0];
Screen('TextSize', window, textSize);

[screenX, screenY] = Screen('WindowSize', window);

PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

Screen('TextStyle', window, 0);
DrawFormattedText(window, double('接下来进行有反馈的回合'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('按空格键开始'), 'center', Rect(4) * 0.5, textColor);

label_fontsize = 40;
trial_wid = 150;
trial_hei = 179;
label_x = Rect(3)*0.02;
label_y = Rect(4)*0.02;
trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];

Screen('TextSize', window, label_fontsize);
DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
Screen('TextSize', window, textSize);
Screen('DrawTexture', window, PicTexture, [], trial_pos);

Screen('Flip', window);
while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('Space'))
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

for i = 1:nRound
    try
        Eyelink('Message', sprintf('TRIALID %d', i));

        fixSuccess = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
        if ~fixSuccess
            Eyelink('Message', sprintf('RES_TRIAL_%d_FIXATION_TIMEOUT', i));
        end

        ShowCursor('Arrow', window);
        DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
        Screen('Flip', window);
        Eyelink('Message', sprintf('RES_TRIAL_%d_FIX_ONSET', i));
        WaitSecs(1.0);

        ShowCursor('Arrow', window);

        Screen('DrawTexture', window, PicTexture, [], trial_pos);

        DrawFormattedText(window, [double('总代币数：'), double(num2str(totalScore))], 2 * Rect(3) / 3, Rect(4)/5, textColor);
        Screen('TextSize', window, label_fontsize);
        DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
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
            if any(buttons)
                if x >= betBtnX1 && x <= betBtnX2 && y >= betBtnY1 && y <= betBtnY2
                    haveres(i, 1) = 1;
                    haveres(i, 2) = GetSecs - startTime;
                    clicked = true;
                    Eyelink('Message', 'RESPONSE_MADE');
                elseif x >= noBetBtnX1 && x <= noBetBtnX2 && y >= noBetBtnY1 && y <= noBetBtnY2
                    haveres(i, 1) = 0;
                    haveres(i, 2) = GetSecs - startTime;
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

        opponentChoice = opponentActions(i);
        haveres(i, 3) = opponentChoice;

        if (haveres(i, 1) == 1) && (opponentChoice == 1)
            score = 1;
        elseif (haveres(i, 1) == 1) && (opponentChoice == 0)
            score = -1;
        elseif (haveres(i, 1) == 0) && (opponentChoice == 1)
            score = 0;
        else
            score = 0;
        end

        haveres(i, 4) = score;
        totalScore = totalScore + score;

        myActionString = actionToString(haveres(i, 1));

        if score >= 0
            scoreDescription = '获得';
        else
            scoreDescription = '失去';
        end

        HideCursor;
        DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
        Screen('DrawTexture', window, PicTexture, [], trial_pos);
        Screen('TextSize', window, label_fontsize);
        DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
        Screen('TextSize', window, textSize);

        Screen('Flip', window);
        Eyelink('Message', sprintf('RES_TRIAL_%d_EXPECTANCY_ONSET', i));
        WaitSecs(0.5);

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

        Screen('TextSize', window, textSize);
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

        DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
        Screen('Flip', window);
        Eyelink('Message', sprintf('RES_TRIAL_%d_ITI_ONSET', i));
        WaitSecs(1.5);

    catch ME
        fprintf('!!! [RESPONSE] trial %d 崩溃！错误: %s\n', i, ME.message);
        fprintf('!!! [RESPONSE] 崩溃位置: %s 第%d行\n', ME.stack(1).name, ME.stack(1).line);
        Screen('Close', PicTexture);
        Eyelink('StopRecording');
        sca;
        rethrow(ME);
    end
end

Eyelink('StopRecording');

Screen('DrawTexture', window, PicTexture, [], trial_pos);
Screen('TextSize', window, textSize);
DrawFormattedText(window, double('本轮投币结束'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('按空格键进入下一步'), 'center', Rect(4) * 0.5, textColor);
Screen('TextSize', window, label_fontsize);
DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
Screen('TextSize', window, textSize);
Screen('DrawTexture', window, PicTexture, [], trial_pos);

Screen('Flip', window);
Screen('Close', PicTexture);

while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('Space'))
            break;
        elseif keyCode(KbName('ESCAPE'))
            sca;
            return;
        elseif keyCode(P_key)
            EyelinkDoTrackerSetup(el);
            KbWait;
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
textPosY = buttonY + (buttonHeight - textHeight) / 2 + 30;
DrawFormattedText(window, text, textPosX, textPosY, textColor);
end

function actionString = actionToString(action)
if action == 1
    actionString = '投注';
else
    actionString = '不投注';
end
end

function actions = generateOpponentActions(prob, nRound)
numOnes = round(0.2 * prob);
numFullBlocks = floor(nRound / 20);
remainder = mod(nRound, 20);

actions = zeros(1, nRound);
idx = 1;

for i = 1:numFullBlocks
    block = [ones(1, numOnes), zeros(1, 20 - numOnes)];
    block = block(randperm(20));
    actions(idx:idx + 19) = block;
    idx = idx + 20;
end

if remainder > 0
    partialWins = max(0, round(numOnes / 20 * remainder));
    block = [ones(1, partialWins), zeros(1, remainder - partialWins)];
    block = block(randperm(remainder));
    actions(idx:idx + remainder - 1) = block;
end
end
