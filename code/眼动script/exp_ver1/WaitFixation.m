function success = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration, el, P_key)
% WaitFixation   Gaze-contingent fixation check.
%   Forces the subject to maintain central fixation for `fixation_duration` seconds.
%   Returns true if fixation achieved, false otherwise.
%
%   During the loop:
%     - 'P' key triggers Eyelink recalibration (EyelinkDoTrackerSetup)
%     - Timed out after 30 seconds to prevent freeze in dummy mode
%
%   Reference: newexp3_ac.m (robust gaze-contingent loop)

    eye_used = Eyelink('EyeAvailable');
    if eye_used == el.BINOCULAR
        eye_used = el.LEFT_EYE;
    end
    
    % Draw central fixation cross on gray background
    Screen('FillRect', window, [128 128 128]);  % 确保灰色背景
    Screen('TextSize', window, 100);
    DrawFormattedText(window, double('+'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    
    % ====== Dummy mode / no eye-link detection fallback ======
    % 如果无可用眼动数据（dummy mode 或连接问题），直接等待固定时长后返回
    if eye_used == -1 || Eyelink('NewFloatSampleAvailable') <= 0
        WaitSecs(fixation_duration);
        success = true;
        return;
    end
    % ==========================================================
    
    ncount = 1;
    TimeMat = NaN(1, 10000);
    mx = 0;
    my = 0;
    timeout_start = GetSecs;
    max_wait = 30;  % 最多等待30秒（防止意外死锁）
    
    while 1
        % Safety timeout
        if GetSecs - timeout_start > max_wait
            success = false;
            return;
        end
        
        error = Eyelink('CheckRecording');
        if error ~= 0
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
        
        % Check if gaze is within central circular region
        if (mx - xcenter)^2 + (my - ycenter)^2 <= (fixeyelength / 2)^2
            TimeMat(ncount) = GetSecs;
            if (TimeMat(ncount) - TimeMat(1)) > fixation_duration
                success = true;
                return;
            end
            ncount = ncount + 1;
        else
            ncount = 1; % Reset counter if gaze drifts away
        end
        
        % Allow experimenter to press 'P' for recalibration
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown && keyCode(P_key)
            EyelinkDoTrackerSetup(el);
            KbWait;
            % Restart fixation timer after recalibration
            ncount = 1;
            TimeMat = NaN(1, 10000);
        end
        
        WaitSecs(0.001);
    end
    success = false;
end
