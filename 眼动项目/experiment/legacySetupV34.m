function ok=legacySetupV34(window,el)
% Explicit fallback for older PTB installations. This vendor call may block.
ok=false;
eyeV34('calibrated',false);
if ~eyeV34('opened') || eyeV34('raw','IsConnected')<=0, return; end
eyeV34('raw','Command','set_idle_mode');
try
    EyelinkDoTrackerSetup(el);
catch ME
    eyeV34('fault',['Legacy setup: ' ME.message]); return;
end
fprintf('Legacy setup returned. Verify Host validation, then Display Ctrl+F8. Ctrl+F10 behavior only, Ctrl+F12 safe stop.\n');
Screen('FillRect',window,[128 128 128]); Screen('Flip',window);
t=GetSecs;
while GetSecs-t<60
    k=eyeHotkeyV34();
    if k==8
        waitReleaseV34; ok=eyeRestoreV34();
        if ok, eyeV34('calibrated',true); eyeV34('note','LEGACY_SETUP_ACCEPTED operator'); end
        return;
    elseif k==10
        eyeBehaviorV34(); ok=true; return;
    elseif k==12
        error('Experiment:UserAbort','Legacy setup safe stop');
    end
    WaitSecs(.02);
end
end
