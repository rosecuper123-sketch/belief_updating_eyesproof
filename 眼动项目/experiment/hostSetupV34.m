function ok=hostSetupV34(window,el)
% Nonblocking Host-driven calibration: Host camera/setup/Calibrate/Validate,
% Display draws actual targets using TargetCheck. Operator confirms VALIDATION
% on Host, then Display Ctrl+F8. No fake success based on a CalResult alone.
ok=false;
if ~eyeV34('opened') || eyeV34('raw','IsConnected')<=0, return; end
eyeV34('calibrated',false);
eyeV34('raw','StopRecording');
if eyeV34('raw','Command','set_idle_mode')~=0, return; end
if eyeV34('raw','StartSetup',0)~=0, return; end
if eyeV34('raw','WaitForModeReady',500)~=0, return; end
fprintf('Host: Camera Setup, C calibration, V validation. After accepting validation press DISPLAY Ctrl+F8. Ctrl+F7 legacy setup (may block), F10 behavior, F12 stop.\n');
t=GetSecs; prev=[NaN NaN NaN];
while GetSecs-t<180
    k=eyeHotkeyV34();
    if k==12, error('Experiment:UserAbort','Setup safe stop'); end
    if k==10, eyeBehaviorV34(); ok=true; return; end
    if k==8
        waitReleaseV34; ok=eyeRestoreV34();
        if ok, eyeV34('calibrated',true); eyeV34('note','SETUP_ACCEPTED operator verified Host validation'); end
        return;
    elseif k==7
        waitReleaseV34; ok=legacySetupV34(window,el); return;
    end
    try
        [visible,x,y]=Eyelink('TargetCheck');
        if visible<0, error('EyeV34:Target','TargetCheck failed'); end
        state=[visible x y];
        if ~isequaln(state,prev)
            Screen('FillRect',window,[128 128 128]);
            if visible==1
                drawTargetV34(window,x,y,el);
            end
            Screen('Flip',window); prev=state;
        end
    catch ME
        eyeV34('fault',['TargetCheck: ' ME.message]); return;
    end
    WaitSecs(.01);
end
eyeV34('note','SETUP_TIMEOUT');
end
