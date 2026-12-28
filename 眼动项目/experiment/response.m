function [haveres, totalScore, trialLog] = response(window, Rect, prob_real, nRound, prob_fake, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, global_trial_start, block_index, block_phase, plan)
% global_trial_start/block_index/block_phase: 全局唯一试次编号与区块元信息

totalScore = 100;
haveres = zeros(nRound, 4);
opponentActions=plan.win(global_trial_start+(0:nRound-1));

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
debugV3('capture',window,sprintf('B%d_intro',block_index));
WaitSecs(0.3);
while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('Space'))
            break;
        elseif keyCode(KbName('ESCAPE'))
            Screen('Close', PicTexture);
            sca;
            if debugV3('active'), error('Experiment:UserAbort','ESC'); end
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

attempt=0;
i = 1;
midDriftTrial = floor(nRound / 2) + 1;
midDriftDone = false;
while i <= nRound
    if ~midDriftDone && nRound >= 2 && i == midDriftTrial
        Eyelink('Message','BREAK_START');
        HideCursor;
        DrawFormattedText(window,double('请休息30秒，随后进行漂移校正'),'center','center',textColor);
        Screen('Flip',window);
        untilTime=GetSecs+plan.pause;
        debugV3('capture',window,sprintf('B%d_midbreak',block_index));
        while GetSecs<untilTime
            [~,~,keys]=KbCheck;
            if keys(KbName('ESCAPE')), error('Experiment:UserAbort','ESC'); end
            WaitSecs(.02);
        end
        Eyelink('Message','BREAK_END');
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
    
    recordPath=debugV3('active');
    if recordPath, samples=zeros(2048,5); end
    attempt=attempt+1;
    HideCursor;
    assert(Eyelink('StartRecording')==0,'EyeLink recording failed');
    WaitSecs(0.1);
    Eyelink('Message', sprintf('TRIALID %d', tid));
    Eyelink('Message', sprintf('BLOCK_INDEX %d', block_index));
    Eyelink('Message', sprintf('BLOCK_PHASE %s', upper(block_phase)));
    Eyelink('Message', sprintf('TRIAL_IN_BLOCK %d', i));
    Eyelink('Message','VERSION 3');
    Eyelink('Message',sprintf('ATTEMPT_ID %d',attempt));
    Eyelink('Command', 'clear_screen 0');
    fixBoxHalf = fixeyelength / 2;
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(xcenter - fixBoxHalf), round(ycenter - fixBoxHalf), ...
        round(xcenter + fixBoxHalf), round(ycenter + fixBoxHalf));
    
    if plan.simulated
        WaitSecs(plan.hold); fixSuccess=true; recalibrated=false;
    else
        [fixSuccess, recalibrated] = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    end
    if recalibrated || ~fixSuccess
        Eyelink('Message','RETRY');
        Eyelink('Message','TRIAL_RESULT 1');
        Eyelink('StopRecording');
        EyelinkDoTrackerSetup(el);
        KbWait;
        continue;
    end
    Screen('TextSize',window,textSize);
    SetMouse(xcenter, ycenter, window);
    Screen('TextSize', window, textSize);
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    Eyelink('Message', 'SYNCTIME_FIX');
    Eyelink('Message', sprintf('RES_TRIAL_%d_FIX_ONSET', tid));
    trialLog(i).baseline = VBLTimestamp;
    Eyelink('Message','BASELINE_ONSET');
    frame=Screen('GetFlipInterval',window);
    deadline=VBLTimestamp+plan.baseline-frame/2;
    debugV3('capture',window,sprintf('B%d_baseline',block_index));
    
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
    
    [VBLTimestamp,~,~,missed]=Screen('Flip',window,deadline);
    trialLog(i).stimulus=VBLTimestamp;
    trialLog(i).stimMiss=missed;
    Eyelink('Message', 'SYNCTIME');
    Eyelink('Message', 'STIMULUS_ONSET');
    debugV3('capture',window,sprintf('B%d_choice',block_index));
    
    ShowCursor('Arrow',window);
    startTime=VBLTimestamp;
    [mx,my,held]=GetMouse(window);
    if recordPath
        pathN=1;
        samples(1,:)=[GetSecs-startTime mx my double(held(1)) double(any(held))];
    end
    ready=~any(held);
    restart=false;
    clicked = false;
    while ~clicked
        [x, y, buttons] = GetMouse(window);
        if recordPath
            pollTime=GetSecs;
            pathN=pathN+1;
            if pathN>size(samples,1), samples(2*pathN,5)=0; end
            samples(pathN,:)=[pollTime-startTime x y double(buttons(1)) double(any(buttons))];
        end
        if ~any(buttons), ready=true; end
        if ready && any(buttons)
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
            Eyelink('Message','TRIAL_RESULT 2');
            error('Experiment:UserAbort','ESC');
        elseif keyCode(P_key) && ~clicked
            Eyelink('Message','RETRY');
            Eyelink('Message','TRIAL_RESULT 1');
            Eyelink('StopRecording');
            EyelinkDoTrackerSetup(el);
            KbWait;
            restart=true;
            break;
        end
        WaitSecs(0.01);
    end
    if restart, continue; end
    trialLog(i).id=tid;
    trialLog(i).attempt=attempt;
    trialLog(i).response=startTime+haveres(i,2);
    if debugV3('active'), Eyelink('Message',sprintf('DBG_CHOICE %d %d',tid,haveres(i,1))); end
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
    trialLog(i).expect=VBLTimestamp;
    deadline=VBLTimestamp+plan.expect(tid)-frame/2;
    debugV3('capture',window,sprintf('B%d_expect',block_index));
    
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
    [VBLTimestamp,~,~,missed]=Screen('Flip',window,deadline);
    trialLog(i).feedback=VBLTimestamp;
    trialLog(i).fbMiss=missed;
    Eyelink('Message', 'SYNCTIME');
    Eyelink('Message', sprintf('RES_TRIAL_%d_FB_ONSET_SCORE_%d', tid, score));
    Eyelink('Message',sprintf('OUTCOME %d',opponentChoice));
    deadline=VBLTimestamp+plan.feedback-frame/2;
    if debugV3('active'), Eyelink('Message',sprintf('DBG_SCORE %d %d %d',tid,score,totalScore)); end
    debugV3('capture',window,sprintf('B%d_feedback_bet%d_win%d',block_index,haveres(i,1),opponentChoice));
    save(fullfile(plan.root,sprintf('S%02d_B%d.mat',plan.subject,block_index)),'trialLog','haveres','totalScore','i');
    
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp,~,~,missed]=Screen('Flip',window,deadline);
    trialLog(i).iti=VBLTimestamp;
    trialLog(i).itiMiss=missed;
    Eyelink('Message','FB_OFFSET');
    Eyelink('Message', sprintf('RES_TRIAL_%d_ITI_ONSET', tid));
    debugV3('capture',window,sprintf('B%d_iti',block_index));
    WaitSecs('UntilTime',VBLTimestamp+plan.iti(tid));
    trialLog(i).itiEnd=GetSecs;
    Eyelink('Message','ITI_OFFSET');
    Eyelink('Message','TRIAL_RESULT 0');
    WaitSecs(.1);
    Eyelink('StopRecording');
    if recordPath
        mouse=struct('trial',tid,'block',block_index,'attempt',attempt, ...
            'stimulus',startTime,'response',trialLog(i).response, ...
            'rects',[betBtnX1 betBtnY1 betBtnX2 betBtnY2; noBetBtnX1 noBetBtnY1 noBetBtnX2 noBetBtnY2], ...
            'samples',samples(1:pathN,:));
        save(fullfile(plan.root,sprintf('mouse_T%03d.mat',tid)),'mouse','-v7');
    end
    debugV3('meta',sprintf('complete T%d B%d attempt%d',tid,block_index,attempt));
    attempt=0;
    save(fullfile(plan.root,sprintf('S%02d_B%d.mat',plan.subject,block_index)),'trialLog','haveres','i');

    i = i + 1;
end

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
            if debugV3('active'), error('Experiment:UserAbort','ESC'); end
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

