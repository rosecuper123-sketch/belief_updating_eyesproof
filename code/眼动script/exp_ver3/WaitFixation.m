function success = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration, el, P_key)
% WaitFixation   Gaze-contingent fixation check.
%   Forces the subject to maintain central fixation for `fixation_duration` seconds.
%   Returns true if fixation achieved, false otherwise.
%
%   Visual feedback:
%     - Black '+' when gaze is outside ROI
%     - Green '+' when gaze enters ROI (real-time feedback)
%     - Instruction text below the cross
%
%   During the loop:
%     - 'P' key triggers Eyelink recalibration (EyelinkDoTrackerSetup)
%     - Timed out after 30 seconds to prevent freeze in dummy mode

    oldTextSize = Screen('TextSize', window);

    eye_used = Eyelink('EyeAvailable');
    if eye_used == el.BINOCULAR
        eye_used = el.LEFT_EYE;
    end
    
    if eye_used == -1 || Eyelink('NewFloatSampleAvailable') <= 0
        Screen('FillRect', window, [128 128 128]);
        armLen = 35;
        crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                       ycenter, ycenter, ycenter-armLen, ycenter+armLen];
        Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
        Screen('TextSize', window, 30);
        DrawFormattedText(window, double('请注视屏幕中央的十字'), 'center', ycenter + 100, [0 0 0]);
        Screen('Flip', window);
        WaitSecs(fixation_duration);
        success = true;
        Screen('TextSize', window, oldTextSize);
        return;
    end
    
    Eyelink('Command', 'clear_screen 0');
    Eyelink('Message', 'FIXATION_CHECK_START');
    
    ncount = 1;
    TimeMat = NaN(1, 10000);
    mx = 0;
    my = 0;
    timeout_start = GetSecs;
    max_wait = 30;
    
    while 1
        if GetSecs - timeout_start > max_wait
            Eyelink('Message', 'FIXATION_CHECK_TIMEOUT');
            success = false;
            Screen('TextSize', window, oldTextSize);
            return;
        end
        
        error = Eyelink('CheckRecording');
        if error ~= 0
            Eyelink('Message', 'FIXATION_CHECK_RECORDING_ERROR');
            break;
        end
        
        if Eyelink('NewFloatSampleAvailable') > 0
            evt = Eyelink('NewestFloatSample');
            if eye_used ~= -1
                x = evt.gx(eye_used+1);
                y = evt.gy(eye_used+1);
                if x ~= el.MISSING_DATA && y ~= el.MISSING_DATA && evt.pa(eye_used+1) > 0
                    mx = x;
                    my = y;
                end
            end
        end
        
        in_roi = (mx - xcenter)^2 + (my - ycenter)^2 <= (fixeyelength / 2)^2;
        
        Screen('FillRect', window, [128 128 128]);
        armLen = 35;
        crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                       ycenter, ycenter, ycenter-armLen, ycenter+armLen];
        if in_roi
            Screen('DrawLines', window, crossCoords, 4, [0 180 0]);
            elapsed = GetSecs - TimeMat(1);
            if isnan(elapsed), elapsed = 0; end
            remaining = max(0, fixation_duration - elapsed);
            Screen('TextSize', window, 30);
            DrawFormattedText(window, double(sprintf('保持注视... %.1f 秒', remaining)), ...
                'center', ycenter + 100, [0 128 0]);
        else
            Screen('DrawLines', window, crossCoords, 4, [255 0 0]);
            Screen('TextSize', window, 30);
            DrawFormattedText(window, double('请注视屏幕中央的十字'), 'center', ycenter + 100, [0 0 0]);
        end
        
        Screen('Flip', window);
        
        if in_roi
            TimeMat(ncount) = GetSecs;
            if (TimeMat(ncount) - TimeMat(1)) > fixation_duration
                success = true;
                Eyelink('Message', 'FIXATION_CHECK_SUCCESS');
                Screen('TextSize', window, oldTextSize);
                return;
            end
            ncount = ncount + 1;
        else
            ncount = 1;
            TimeMat = NaN(1, 10000);
        end
        
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown && keyCode(P_key)
            EyelinkDoTrackerSetup(el);
            KbWait;
            ncount = 1;
            TimeMat = NaN(1, 10000);
            timeout_start = GetSecs;
            Eyelink('Command', 'clear_screen 0');
        end
        
        WaitSecs(0.001);
    end
    success = false;
    Screen('TextSize', window, oldTextSize);
end
