function aborted = runBlockDriftCorrection(window,Rect,textColor,textSize,el,P_key,stageLabel,messageTag)
% Standard PTB drift correction, operator confirmation after return.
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
        if k==8 && eyeRestoreV34(), eyeV34('note','DRIFT_SKIPPED before start'); return; end
        if k==10, eyeBehaviorV34(); return; end
        if k==9 || keys(P_key), safeSetupV34(window,el); return; end
        eyeRecoveryV34(window,el,'Operator interrupted drift prompt'); return;
    end
    if keys(KbName('Space')), break; end
    WaitSecs(.01);
end
waitReleaseV34;
eyeV34('call','Message',sprintf('%s_DRIFT_CORR_START',messageTag));
% No automatic retry, no nested setup, no raw mode-reset. Native function
% may block; all completed trial data were saved before entering this prompt.
if ~strcmp(eyeV34('mode'),'eye')
    eyeRecoveryV34(window,el,'Eye fault before drift'); return;
end
eyeV34('note','NATIVE_BEGIN EyelinkDoDriftCorrection');
try
    EyelinkDoDriftCorrection(el,round(Rect(3)/2),round(Rect(4)/2),1,0);
    eyeV34('note','NATIVE_END EyelinkDoDriftCorrection');
catch ME
    eyeV34('fault',['Standard drift: ' ME.message]);
    eyeRecoveryV34(window,el,'Drift call failed'); return;
end
k=confirmEyeV341(window,'Host drift correction accepted');
if k==8
    if eyeRestoreV34()
        eyeV34('note','DRIFT_ACCEPTED operator');
        eyeV34('call','Message',sprintf('%s_DRIFT_CORR_END',messageTag));
    else
        eyeRecoveryV34(window,el,'No confirmed calibration after drift');
    end
elseif k==9
    safeSetupV34(window,el);
elseif k==10
    eyeBehaviorV34();
elseif k==12
    aborted=true;
end
end
