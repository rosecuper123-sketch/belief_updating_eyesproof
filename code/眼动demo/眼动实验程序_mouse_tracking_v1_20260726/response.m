function [haveres, totalScore, mouseData] = response(window, Rect, prob_real, nRound, prob_fake, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, global_trial_start, block_index, block_phase)
% global_trial_start/block_index/block_phase: 全局唯一试次编号与区块元信息

totalScore = 100;
haveres = zeros(nRound, 4);
opponentActions = generateOpponentActions(prob_real, nRound);

% 鼠标轨迹只保存在行为数据中，不向 EyeLink 发送额外消息。
% 采样点先按 trial 缓存在数值矩阵中，block 结束后再统一拼接为 table。
mouseSampleChunks = cell(nRound, 1);
trialGlobalId = nan(nRound, 1);
trialBlockIndex = nan(nRound, 1);
trialInBlock = nan(nRound, 1);
trialChoiceOnset = nan(nRound, 1);
trialResponseTime = nan(nRound, 1);
trialChoice = nan(nRound, 1);
trialSampleCount = zeros(nRound, 1);
trialRecordingComplete = false(nRound, 1);

mouseData.samples = table('Size', [0 11], ...
    'VariableTypes', {'double','double','double','double','double','double', ...
    'double','double','logical','logical','logical'}, ...
    'VariableNames', {'global_trial_id','block_index','trial_in_block', ...
    'sample_index','sample_time_getsecs','time_from_choice_onset_sec', ...
    'x_px','y_px','left_button','middle_button','right_button'});
mouseData.trials = table('Size', [0 18], ...
    'VariableTypes', {'double','double','double','double','double','double', ...
    'double','logical','double','double','double','double','double','double', ...
    'double','double','double','double'}, ...
    'VariableNames', {'global_trial_id','block_index','trial_in_block', ...
    'choice_onset_getsecs','response_time_sec','choice','n_samples', ...
    'recording_complete','screen_width_px','screen_height_px', ...
    'bet_button_x1','bet_button_y1','bet_button_x2','bet_button_y2', ...
    'nobet_button_x1','nobet_button_y1','nobet_button_x2','nobet_button_y2'});

buttonWidth = 300;
buttonHeight = 150;
textSize = 45;
textColor = [0 0 0];
Screen('TextSize', window, textSize);

[screenX, screenY] = Screen('WindowSize', window);

PicTexture = Screen('MakeTexture', window, imgRGBA{selectedButton});
Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

DrawFormattedText(window, double('接下来进行有反馈的回合'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('按空格键开始'), 'center', Rect(4) * 0.5, textColor);

label_fontsize = 35;
trial_wid = 150;
trial_hei = 179;
label_x = Rect(3)*0.02;
label_y = 90;
trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];

Screen('TextSize', window, label_fontsize);
DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
Screen('TextSize', window, textSize);
Screen('DrawTexture', window, PicTexture, [], trial_pos);

Screen('Flip', window);
WaitSecs(0.3);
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
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
        end
    end
    WaitSecs(0.01);
end

i = 1;
midDriftTrial = floor(nRound / 2) + 1;
midDriftDone = false;
while i <= nRound
    if ~midDriftDone && nRound >= 2 && i == midDriftTrial
        aborted = runBlockDriftCorrection( ...
            window, Rect, textColor, textSize, el, P_key, ...
            '有反馈回合中段', ...
            sprintf('BLOCK%d_MID_RESPONSE', block_index));
        if aborted
            error('Experiment:UserAbort', '实验被用户或校准界面终止');
        end
        midDriftDone = true;
    end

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
        Eyelink('Message', sprintf('RES_TRIAL_%d_RECALIBRATED', tid));
        Eyelink('StopRecording');
        continue;
    end
    if ~fixSuccess
        Eyelink('Message', sprintf('RES_TRIAL_%d_FIXATION_TIMEOUT', tid));
    end

    SetMouse(xcenter, ycenter, window);
    ShowCursor('Arrow', window);
    Screen('TextSize', window, textSize);
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', 'SYNCTIME_FIX');
    Eyelink('Message', sprintf('RES_TRIAL_%d_FIX_ONSET', tid));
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
    
    [choiceOnset, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', 'SYNCTIME');
    Eyelink('Message', 'STIMULUS_ONSET');
    
    startTime = GetSecs;
    trialSamples = zeros(512, 7);
    sampleCount = 0;
    trajectoryInterrupted = false;
    clicked = false;
    while ~clicked
        [x, y, buttons] = GetMouse;
        sampleTime = GetSecs;
        sampleCount = sampleCount + 1;
        if sampleCount > size(trialSamples, 1)
            trialSamples = [trialSamples; zeros(size(trialSamples, 1), 7)]; %#ok<AGROW>
        end

        buttonState = false(1, 3);
        nButtons = min(3, numel(buttons));
        if nButtons > 0
            buttonState(1:nButtons) = logical(buttons(1:nButtons));
        end
        trialSamples(sampleCount, :) = [sampleTime, sampleTime - choiceOnset, ...
            double(x), double(y), double(buttonState)];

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
            Eyelink('Message', 'TRIAL_RESULT 0');
            WaitSecs(0.1);
            Eyelink('StopRecording');
            Screen('Close', PicTexture);
            sca;
            return;
        elseif keyCode(P_key)
            % 保持原实验流程，但把跨越完整校准的鼠标轨迹标记为不完整，
            % 供离线 QC 排除。
            trajectoryInterrupted = true;
            EyelinkDoTrackerSetup(el);
            KbWait;
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
        end
        WaitSecs(0.01);
    end

    trialSamples = trialSamples(1:sampleCount, :);
    mouseSampleChunks{i} = table( ...
        repmat(double(tid), sampleCount, 1), ...
        repmat(double(block_index), sampleCount, 1), ...
        repmat(double(i), sampleCount, 1), ...
        (1:sampleCount)', ...
        trialSamples(:, 1), trialSamples(:, 2), ...
        trialSamples(:, 3), trialSamples(:, 4), ...
        logical(trialSamples(:, 5)), logical(trialSamples(:, 6)), ...
        logical(trialSamples(:, 7)), ...
        'VariableNames', mouseData.samples.Properties.VariableNames);

    trialGlobalId(i) = tid;
    trialBlockIndex(i) = block_index;
    trialInBlock(i) = i;
    trialChoiceOnset(i) = choiceOnset;
    trialResponseTime(i) = haveres(i, 2);
    trialChoice(i) = haveres(i, 1);
    trialSampleCount(i) = sampleCount;
    trialRecordingComplete(i) = ~trajectoryInterrupted;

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
    if score >= 0, scoreDescription = '获得'; else, scoreDescription = '失去'; end

    HideCursor;
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', sprintf('RES_TRIAL_%d_EXPECTANCY_ONSET', tid));
    expectancy_time = 1.0 + rand() * 0.5;
    WaitSecs(expectancy_time);
    
    if score == 1
        line1 = [double('你选择'), double(myActionString)];
        line2 = [double('开奖结果为中奖')];
        line3 = [double('恭喜,你本轮'), double(scoreDescription), double(num2str(abs(score))), double('枚代币!')];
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
        line3 = [double('很遗憾,你'), double(scoreDescription), double(num2str(abs(score))), double('枚代币')];
    end

    Screen('DrawTexture', window, PicTexture, [], trial_pos);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, line1, 'center', Rect(4) * 0.40, textColor);
    DrawFormattedText(window, line2, 'center', Rect(4) * 0.48, textColor);
    DrawFormattedText(window, line3, 'center', Rect(4) * 0.56, textColor);
    DrawFormattedText(window, [double('总代币数：'), double(num2str(totalScore))], 2 * Rect(3) / 3, label_y , textColor);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', 'SYNCTIME');
    Eyelink('Message', sprintf('RES_TRIAL_%d_FB_ONSET_SCORE_%d', tid, score));
    WaitSecs(2.0);
    
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', sprintf('RES_TRIAL_%d_ITI_ONSET', tid));
    Eyelink('Message', 'TRIAL_RESULT 0');
    iti_duration = 2.5 + rand() * 1.5;
    WaitSecs(iti_duration);

    WaitSecs(0.1);
    Eyelink('StopRecording');

    i = i + 1;
end

nonEmptyChunks = ~cellfun(@isempty, mouseSampleChunks);
if any(nonEmptyChunks)
    mouseData.samples = vertcat(mouseSampleChunks{nonEmptyChunks});
end

mouseData.trials = table( ...
    trialGlobalId, trialBlockIndex, trialInBlock, trialChoiceOnset, ...
    trialResponseTime, trialChoice, trialSampleCount, trialRecordingComplete, ...
    repmat(double(screenX), nRound, 1), repmat(double(screenY), nRound, 1), ...
    repmat(double(betBtnX1), nRound, 1), repmat(double(betBtnY1), nRound, 1), ...
    repmat(double(betBtnX2), nRound, 1), repmat(double(betBtnY2), nRound, 1), ...
    repmat(double(noBetBtnX1), nRound, 1), repmat(double(noBetBtnY1), nRound, 1), ...
    repmat(double(noBetBtnX2), nRound, 1), repmat(double(noBetBtnY2), nRound, 1), ...
    'VariableNames', mouseData.trials.Properties.VariableNames);

Screen('DrawTexture', window, PicTexture, [], trial_pos);
DrawFormattedText(window, double('本轮投币结束'), 'center', Rect(4) * 0.4, textColor);
DrawFormattedText(window, double('按空格键进入下一步'), 'center', Rect(4) * 0.5, textColor);
Screen('TextSize', window, label_fontsize);
DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
Screen('TextSize', window, textSize);
Screen('DrawTexture', window, PicTexture, [], trial_pos);
Screen('Close', PicTexture);
Screen('Flip', window);

WaitSecs(0.3);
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
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
        end
    end
    WaitSecs(0.01);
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

function actionString = actionToString(action)
if action == 1, actionString = '投注'; else, actionString = '不投注'; end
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
