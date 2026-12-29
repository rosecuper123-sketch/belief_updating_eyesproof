function aborted = runBlockDriftCorrection(window,Rect,textColor,textSize,el,P_key,stageLabel,messageTag)
% Operator-controlled and bounded drift correction. No nested blocking setup.
aborted=false;
if strcmp(eyeV34('mode'),'behavior'), return; end
if strcmp(eyeV34('mode'),'pending'), eyeRecoveryV34(window,el,'Before midpoint drift'); end
if strcmp(eyeV34('mode'),'behavior'), return; end
lines={['接下来进入',stageLabel], ...
    '为保证后续眼动记录稳定，现在进行一次漂移校正。', ...
    '请保持头部不动，并注视屏幕中央位置。', ...
    '主试确认后，按空格开始漂移校正。'};
Screen('FillRect',window,[128 128 128]); Screen('TextSize',window,textSize);
lineSpacing=round(textSize*1.3); footerGap=round(textSize*1.8);
startY=Rect(4)*.5-((numel(lines)-1)*lineSpacing+footerGap)/2;
for j=1:numel(lines)
    DrawFormattedText(window,double(lines{j}),'center',startY+(j-1)*lineSpacing,textColor);
end
DrawFormattedText(window,double('按空格开始漂移校正'),'center',startY+(numel(lines)-1)*lineSpacing+footerGap,textColor);
Screen('Flip',window); debugV3('capture',window,[messageTag '_drift_prompt']); WaitSecs(.3);
while true
    k=eyeHotkeyV34(); [~,~,keys]=KbCheck;
    if k==12 || keys(KbName('ESCAPE')), aborted=true; return; end
    if k==8 || k==9 || k==10 || keys(P_key)
        waitReleaseV34;
        if k==8 && eyeV34('calibrated') && eyeRestoreV34(), eyeV34('note','DRIFT_SKIPPED before start'); return; end
        if k==10, eyeBehaviorV34(); return; end
        if k==9 || keys(P_key), safeSetupV34(window,el); return; end
        eyeRecoveryV34(window,el,'Operator interrupted drift prompt'); return;
    end
    if keys(KbName('Space')), break; end
    WaitSecs(.01);
end
waitReleaseV34;
eyeV34('call','Message',sprintf('%s_DRIFT_CORR_START',messageTag));
ok=false;
x=round(Rect(3)/2); y=round(Rect(4)/2);
% Flush stale results, then use SDK nonblocking start (dtype=0).
eyeV34('raw','CalResult');
if eyeV34('raw','DriftCorrStart',x,y,0)==0 && eyeV34('raw','WaitForModeReady',500)==0
    Screen('FillRect',window,[128 128 128]); drawTargetV34(window,x,y,el); Screen('Flip',window);
    fprintf('Drift: Host accept target or Display Space; Ctrl+F8 skip, Ctrl+F9 recalibrate, Ctrl+F10 behavior, Ctrl+F12 safe stop.\n');
    t=GetSecs; spaceWasDown=false;
    while GetSecs-t<30
        k=eyeHotkeyV34(); [~,~,keys]=KbCheck;
        if k==12, aborted=true; break; end
        if ismember(k,[8 9 10]) || keys(KbName('ESCAPE')), break; end
        pressed=keys(KbName('Space'));
        if pressed && ~spaceWasDown, eyeV34('raw','AcceptTrigger'); end
        spaceWasDown=pressed;
        result=eyeV34('raw','CalResult');
        if result==0
            ok=eyeV34('raw','ApplyDriftCorr')==0 && eyeRestoreV34();
            break;
        elseif any(result==[-1 1 27])
            break;
        end
        WaitSecs(.01);
    end
else
    k=0;
end
Screen('FillRect',window,[128 128 128]); Screen('Flip',window);
if aborted, return; end
if ~ok
    eyeV34('note','DRIFT_NOT_COMPLETED (timeout, cancellation or error)');
    waitReleaseV34;
    if k==8 && eyeV34('calibrated') && eyeRestoreV34()
        eyeV34('note','DRIFT_SKIPPED operator; gate still required');
    elseif k==10
        eyeBehaviorV34();
    elseif k==9 && eyeRestoreV34()
        safeSetupV34(window,el);
    else
        eyeV34('fault','Drift correction not verified');
        eyeRecoveryV34(window,el,'Drift failed or interrupted');
    end
else
    eyeV34('call','Message',sprintf('%s_DRIFT_CORR_END',messageTag));
end
end
