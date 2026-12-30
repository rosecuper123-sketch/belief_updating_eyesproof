function [nores, trialLog] = noresponse(window, Rect, prob, selectedButton, imgRGBA, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold, global_trial_start, block_index, block_phase, nRound, plan)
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
debugV3('capture',window,sprintf('B%d_intro',block_index));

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
            error('Experiment:UserAbort','ESC');
        elseif keyCode(P_key)  % 实验员按P键重新校准
            safeSetupV34(window,el);
            % ===== Display PC Reclaim (P0) =====
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
            % ===================================
        end
    end
    WaitSecs(0.01);
end

attempt=0;
i = 1;
while i <= nRound
    if strcmp(eyeV34('mode'),'pending'), eyeRecoveryV34(window,el,'Before next trial'); end
    operator=eyeHotkeyV34();
    if operator==12, error('Experiment:UserAbort','Safe stop'); end
    if ismember(operator,[9 10 11])
        waitReleaseV34;
        if operator==11, recoverV34(plan.root);
        else, eyeRecoveryV34(window,el,'Operator requested recovery',operator); end
    end
    tid = global_trial_start + i - 1;
    
    recordPath=true; % V3.3: every successful choice, including formal runs
    if recordPath, samples=zeros(2048,5); end
    attempt=attempt+1;
    HideCursor;
    eyeV34('trial',tid,attempt);
    if strcmp(eyeV34('mode'),'eye')
        status=eyeV34('call','StartRecording');
        if status~=0
            eyeV34('call','StopRecording');
            eyeRecoveryV34(window,el,'StartRecording failed');
            attempt=attempt-1; % no TRIALID was sent; retry this attempt ID
            continue; % no stimulus or feedback has been exposed
        end
    end
    WaitSecs(0.1);
    eyeV34('call','Message', sprintf('TRIALID %d', tid));
    eyeV34('call','Message', sprintf('BLOCK_INDEX %d', block_index));
    eyeV34('call','Message', sprintf('BLOCK_PHASE %s', upper(block_phase)));
    eyeV34('call','Message', sprintf('TRIAL_IN_BLOCK %d', i));
    eyeV34('call','Message','VERSION 3');
    eyeV34('call','Message',sprintf('ATTEMPT_ID %d',attempt));
    eyeV34('call','Command', 'clear_screen 0');
    fixBoxHalf = fixeyelength / 2;
    eyeV34('call','Command', 'draw_box %d %d %d %d 15', ...
        round(xcenter - fixBoxHalf), round(ycenter - fixBoxHalf), ...
        round(xcenter + fixBoxHalf), round(ycenter + fixBoxHalf));
    
    if plan.simulated || strcmp(eyeV34('mode'),'behavior')
        if ~plan.simulated
            Screen('FillRect',window,[128 128 128]);
            Screen('DrawLines',window,[xcenter-35 xcenter+35 xcenter xcenter; ycenter ycenter ycenter-35 ycenter+35],4,[0 0 0]);
            Screen('TextSize',window,35);
            DrawFormattedText(window,double('请注视十字中心'),'center',ycenter+90,[0 0 0]);
            Screen('Flip',window);
        end
        WaitSecs(plan.hold); fixSuccess=true; recalibrated=false;
    else
        [fixSuccess, recalibrated] = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration_threshold, el, P_key);
    end
    if recalibrated || ~fixSuccess
        eyeV34('call','Message','RETRY');
        eyeV34('call','Message','TRIAL_RESULT 1');
        eyeV34('call','StopRecording');
        safeSetupV34(window,el);
        continue;
    end
    if strcmp(eyeV34('mode'),'pending')
        eyeV34('call','StopRecording');
        eyeRecoveryV34(window,el,'Eye fault before stimulus');
        continue;
    end
    Screen('TextSize',window,textSize);
    SetMouse(xcenter, ycenter, window);
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    Screen('TextSize', window, 35);
    DrawFormattedText(window, double('请注视十字中心'), 'center', ycenter + 90, [0 0 0]);
    Screen('TextSize', window, textSize);
    [VBLTimestamp, ~, ~, ~, ~] = Screen('Flip', window);
    eyeV34('call','Message', 'SYNCTIME_FIX');
    eyeV34('call','Message', sprintf('NORES_TRIAL_%d_FIX_ONSET', tid));
    trialLog(i).baseline = VBLTimestamp;
    eyeV34('call','Message','BASELINE_ONSET');
    frame=Screen('GetFlipInterval',window);
    deadline=VBLTimestamp+plan.baseline-frame/2;
    debugV3('capture',window,sprintf('B%d_baseline',block_index));
    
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

    [VBLTimestamp,~,~,missed]=Screen('Flip',window,deadline);
    trialLog(i).stimulus=VBLTimestamp;
    trialLog(i).stimMiss=missed;
    eyeV34('call','Message', 'SYNCTIME');
    eyeV34('call','Message', 'STIMULUS_ONSET');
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
    queuedControl=0;

    eyeV34('call','Command', 'draw_box %d %d %d %d 15', ...
        round(betBtnX1), round(betBtnY1), round(betBtnX2), round(betBtnY2));
    eyeV34('call','Command', 'draw_box %d %d %d %d 15', ...
        round(noBetBtnX1), round(noBetBtnY1), round(noBetBtnX2), round(noBetBtnY2));

    while ~clicked
        [x, y, buttons] = GetMouse(window);
        if recordPath
            pollTime=GetSecs;
            pathN=pathN+1;
            if pathN>size(samples,1), samples(2*pathN,5)=0; end
            samples(pathN,:)=[pollTime-startTime x y double(buttons(1)) double(any(buttons))];
        end
        pressed=ready && buttons(1);
        ready=~any(buttons); % release before each new click, including after clicks outside
        if pressed
            if x >= betBtnX1 && x <= betBtnX2 && y >= betBtnY1 && y <= betBtnY2
                HideCursor;
                nores(i, 1) = 1;
                nores(i, 2) = pollTime - startTime;
                clicked = true;
            elseif x >= noBetBtnX1 && x <= noBetBtnX2 && y >= noBetBtnY1 && y <= noBetBtnY2
                HideCursor;
                nores(i, 1) = 0;
                nores(i, 2) = pollTime - startTime;
                clicked = true;
            end
        end
        [~, ~, keyCode] = KbCheck;
        command=eyeHotkeyV34(keyCode);
        if command==10 && ~strcmp(eyeV34('mode'),'behavior')
            eyeBehaviorV34(); % local only; no further MEX calls this run
        elseif ismember(command,[9 11 12]), queuedControl=command; end
        if (keyCode(KbName('ESCAPE')) || command==12) && ~clicked
            error('Experiment:UserAbort','ESC');
        elseif keyCode(P_key) && ~clicked
            eyeV34('call','Message','RETRY');
            eyeV34('call','Message','TRIAL_RESULT 1');
            eyeV34('call','StopRecording');
            safeSetupV34(window,el);
            restart=true;
            break;
        end
        WaitSecs(0.01);
    end
    
    if restart, continue; end
    trialLog(i).id=tid;
    trialLog(i).attempt=attempt;
    trialLog(i).response=startTime+nores(i,2);
    mouse=struct('trial',tid,'block',block_index,'attempt',attempt, ...
        'stimulus',startTime,'response',trialLog(i).response, ...
        'rects',[betBtnX1 betBtnY1 betBtnX2 betBtnY2; noBetBtnX1 noBetBtnY1 noBetBtnX2 noBetBtnY2], ...
        'samples',samples(1:pathN,:));
    journalStart=GetSecs;
    journalV34(plan,tid,block_index,i,nores(i,:),trialLog(i),mouse,'choice', NaN);
    trialLog(i).journal_choice_s=GetSecs-journalStart;
    eyeV34('call','Message','RESPONSE_MADE');
    eyeV34('call','Message',sprintf('DBG_CHOICE %d %d',tid,nores(i,1)));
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
    eyeV34('call','Message', sprintf('NORES_TRIAL_%d_RESP_%d', tid, nores(i, 1)));
    trialLog(i).confirm=VBLTimestamp;
    deadline=VBLTimestamp+1-frame/2;
    debugV3('capture',window,sprintf('B%d_confirm_bet%d',block_index,nores(i,1)));
    
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    [VBLTimestamp,~,~,missed]=Screen('Flip',window,deadline);
    trialLog(i).iti=VBLTimestamp;
    trialLog(i).itiMiss=missed;
    eyeV34('call','Message', sprintf('NORES_TRIAL_%d_ITI_ONSET', tid));
    debugV3('capture',window,sprintf('B%d_iti',block_index));
    WaitSecs('UntilTime',VBLTimestamp+plan.iti(tid));
    trialLog(i).itiEnd=GetSecs;
    journalStart=GetSecs;
    journalV34(plan,tid,block_index,i,nores(i,:),trialLog(i),mouse,'iti_done',NaN);
    trialLog(i).journal_iti_done_s=GetSecs-journalStart;
    eyeV34('call','Message','ITI_OFFSET');
    eyeV34('call','Message','TRIAL_RESULT 0');
    if strcmp(eyeV34('mode'),'eye'), eyeV34('call','CheckRecording'); end
    WaitSecs(.1);
    eyeV34('call','StopRecording');
    trialLog(i).eye_status=eyeV34('status');
    journalV34(plan,tid,block_index,i,nores(i,:),trialLog(i),mouse,'complete',NaN);
    dest=fullfile(plan.root,sprintf('mouse_T%03d.mat',tid));
    assert(~exist(dest,'file'),'Mouse file already exists');
    atomicV34(dest,struct('mouse',mouse));
    debugV3('meta',sprintf('complete T%d B%d attempt%d',tid,block_index,attempt));
    attempt=0;
    atomicV34(fullfile(plan.root,sprintf('S%02d_B%d.mat',plan.subject,block_index)),struct('trialLog',trialLog,'nores',nores,'i',i));

    i = i + 1;
    if queuedControl==12, error('Experiment:UserAbort','Safe stop after completed trial'); end
    if queuedControl==11, recoverV34(plan.root); end
    if ismember(queuedControl,[9 10]), eyeRecoveryV34(window,el,'Operator requested recovery',queuedControl); end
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
