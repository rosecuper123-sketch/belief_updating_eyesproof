function eyeRecoveryV34(window,el,reason,firstChoice)
if nargin<4, firstChoice=0; end
oldText=Screen('TextSize',window);
restore=onCleanup(@()restoreText(window,oldText)); %#ok<NASGU>
% Operator choice. Do not present task stimuli while waiting for recovery.
eyeV34('note',['RECOVERY ' reason]);
while true
    Screen('FillRect',window,[128 128 128]);
    Screen('TextSize',window,32);
    DrawFormattedText(window,double('眼动设备需要调整，请等待主试操作。'),'center','center',[0 0 0]);
    Screen('Flip',window);
    fprintf('EyeLink recovery: %s\nCtrl+F7 legacy, Ctrl+F8 skip (old calibration), Ctrl+F9 setup, Ctrl+F10 behavior only, Ctrl+F12 save/stop\n',reason);
    if firstChoice~=0, k=firstChoice; firstChoice=0;
    else
        while true
            k=eyeHotkeyV34();
            if ismember(k,[7 8 9 10 12]), break; end
            WaitSecs(.02);
        end
    end
    waitReleaseV34;
    if k==12, error('Experiment:UserAbort','Operator requested safe stop'); end
    if k==10
        eyeBehaviorV34(); return;
    elseif k==8
        if eyeV34('calibrated') && eyeRestoreV34(), eyeV34('note','CALIBRATION_SKIPPED operator; gate still required'); return; end
    elseif k==7
        if eyeRestoreV34() && legacySetupV34(window,el), return; end
    elseif k==9
        if eyeRestoreV34()
            if hostSetupV34(window,el), return; end
            eyeV34('fault','Setup not accepted');
        end
    end
    fprintf('EyeLink recovery not verified. Choose again or behavior-only.\n');
end
end

function restoreText(window,v)
try Screen('TextSize',window,v); catch, end
end
