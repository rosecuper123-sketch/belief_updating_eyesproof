function [success, recalibrated] = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration, el, P_key)
% WaitFixation   Gaze-contingent fixation check.
%   Forces the subject to maintain central fixation for `fixation_duration` seconds.
%   [success, recalibrated] = WaitFixation(...)
%     success      : true if fixation achieved
%     recalibrated : true if P-key was pressed (caller should retry trial)
%
%   Visual feedback:
%     - Black '+' when gaze is outside ROI
%     - Green '+' when gaze enters ROI (real-time feedback)
%     - Instruction text below the cross
%
%   During the loop:
%     - 'P' key triggers Eyelink recalibration → Display PC reclaim → break (recalibrated=true)
%     - Timed out after 30 seconds to prevent freeze in dummy mode

    % ===== 输出变量预设 =====
    success = false;
    recalibrated = false;

    oldTextSize = Screen('TextSize', window);

    % ==================== R2014a EyeLink API 兼容层 ====================
    % 确保 el 结构体包含所需的常量，PTB 3.0.13 可能未定义这些字段
    if ~isfield(el, 'BINOCULAR')
        BINOCULAR_VAL = 3;    % EyeLink SDK: 3 = binocular
        LEFT_EYE_VAL   = 0;   % EyeLink SDK: 0 = left eye
        RIGHT_EYE_VAL  = 1;   % EyeLink SDK: 1 = right eye
    else
        BINOCULAR_VAL = el.BINOCULAR;
        LEFT_EYE_VAL   = el.LEFT_EYE;
        RIGHT_EYE_VAL  = el.RIGHT_EYE;
    end
    if ~isfield(el, 'MISSING_DATA')
        MISSING_DATA_VAL = -32768;  % EyeLink SDK 标准缺失值
    else
        MISSING_DATA_VAL = el.MISSING_DATA;
    end
    % ====================================================================

    eye_used = Eyelink('EyeAvailable');
    if eye_used == BINOCULAR_VAL
        eye_used = LEFT_EYE_VAL;
    end
    
    if eye_used == -1 || Eyelink('NewFloatSampleAvailable') <= 0
        Screen('FillRect', window, [128 128 128]);
        armLen = 26;
        crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                       ycenter, ycenter, ycenter-armLen, ycenter+armLen];
        Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
        Screen('TextSize', window, 22);
        DrawFormattedText(window, double('请注视屏幕中央的十字'), 'center', ycenter + 100, [0 0 0]);
        Screen('Flip', window);
        WaitSecs(fixation_duration);
        success = true;
        Screen('TextSize', window, oldTextSize);
        return;
    end
    
    % ===== Host PC: 注视边界框 =====
    Eyelink('Command', 'clear_screen 0');
    fixBoxHalf = fixeyelength / 2;
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(xcenter - fixBoxHalf), round(ycenter - fixBoxHalf), ...
        round(xcenter + fixBoxHalf), round(ycenter + fixBoxHalf));
    % ==============================
    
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
                try
                    % 新版 API (PTB 3.0.14+)
                    x = evt.gx(eye_used+1);
                    y = evt.gy(eye_used+1);
                    pa = evt.pa(eye_used+1);
                catch
                    try
                        % 旧版 API (PTB 3.0.13 及更早)
                        x = evt.GazeX(eye_used+1);
                        y = evt.GazeY(eye_used+1);
                        pa = evt.PupilArea(eye_used+1);
                    catch
                        % 极早期 API
                        x = evt.gazeX(eye_used+1);
                        y = evt.gazeY(eye_used+1);
                        pa = evt.pupilArea(eye_used+1);
                    end
                end
                if x ~= MISSING_DATA_VAL && y ~= MISSING_DATA_VAL && pa > 0
                    mx = x;
                    my = y;
                end
            end
        end
        
        in_roi = (mx - xcenter)^2 + (my - ycenter)^2 <= (fixeyelength / 2)^2;
        
        Screen('FillRect', window, [128 128 128]);
        armLen = 26;
        crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                       ycenter, ycenter, ycenter-armLen, ycenter+armLen];
        if in_roi
            Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
            elapsed = GetSecs - TimeMat(1);
            if isnan(elapsed), elapsed = 0; end
            %remaining = max(0, fixation_duration - elapsed);
            Screen('TextSize', window, 22);
            %DrawFormattedText(window, double(sprintf('保持注视... %.1f 秒', remaining)), ...
                %'center', ycenter + 100, [0 0 0]);
             DrawFormattedText(window, double(sprintf('请保持注视')), ...
             'center', ycenter + 100, [0 0 0]);
        else
            Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
            Screen('TextSize', window, 22);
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
            % ===== Display PC Reclaim (P0) =====
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
            % ===== Host PC: 重新绘制边界框 =====
            Eyelink('Command', 'clear_screen 0');
            % ===================================
            recalibrated = true;
            Screen('TextSize', window, oldTextSize);
            return;
        end
        
        WaitSecs(0.001);
    end
    success = false;
    Screen('TextSize', window, oldTextSize);
end
