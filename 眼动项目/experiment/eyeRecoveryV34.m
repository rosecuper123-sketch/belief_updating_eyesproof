function eyeRecoveryV34(window,el,reason,firstChoice)
if nargin<4, firstChoice=0; end
oldText=Screen('TextSize',window);
restore=onCleanup(@()Screen('TextSize',window,oldText)); %#ok<NASGU>
if strcmp(eyeV34('mode'),'behavior'), return; end
eyeV34('note',['RECOVERY ' reason]);
while true
    Screen('FillRect',window,[128 128 128]);
    Screen('TextSize',window,32);
    DrawFormattedText(window,double('眼动设备需要调整，请等待主试操作。'),'center','center',[0 0 0]);
    Screen('Flip',window);
    fprintf(['EyeLink recovery: %s\nFIRST verify Host is idle and original EDF remains open.\n' ...
        'Ctrl+F8 reuse verified old calibration; Ctrl+F9 standard setup; Ctrl+F10 behavior only; Ctrl+F12 save/stop.\n'],reason);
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
        if eyeRestoreV34()
            eyeV34('note','CALIBRATION_SKIPPED: operator verified Host idle and old calibration; gate required'); return;
        end
        fprintf('No confirmed old calibration. Use F9 or F10.\n');
    elseif ismember(k,[7 9])
        if eyeV34('opened') && legacySetupV34(window,el), return; end
        fprintf('Setup not accepted or original EDF not confirmed open. F10 is always available here.\n');
    end
end
end
