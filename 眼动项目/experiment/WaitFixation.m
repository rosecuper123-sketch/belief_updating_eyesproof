function [success, recalibrated] = WaitFixation(window, xcenter, ycenter, fixeyelength, fixation_duration, el, P_key)
% WaitFixation   Gaze-contingent fixation check.
%   Forces the subject to maintain central fixation for `fixation_duration` seconds.
%   [success, recalibrated] = WaitFixation(...)
%     success      : true if fixation achieved
%     recalibrated : true if P-key was pressed (caller should retry trial)
%
%   Visual feedback:
%     - Black '+' when gaze is outside ROI
%     - Black '+' when gaze enters ROI (real-time feedback)
%     - Instruction text below the cross
%
%   During the loop:
%     - 'P' key triggers Eyelink recalibration → Display PC reclaim → break (recalibrated=true)
%     - Timed out after 10 seconds; caller recalibrates and retries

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
    if eye_used == BINOCULAR_VAL, eye_used = LEFT_EYE_VAL; end
    if eye_used == LEFT_EYE_VAL
        Eyelink('Message','EYE_USED LEFT');
    elseif eye_used == RIGHT_EYE_VAL
        Eyelink('Message','EYE_USED RIGHT');
    else
        Eyelink('Message','EYE_UNAVAILABLE');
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
    
    first = NaN; last = -Inf;
    timeout_start = GetSecs;
    max_wait = 10;
    
    while 1
        if GetSecs - timeout_start > max_wait
            Eyelink('Message', 'FIXATION_CHECK_TIMEOUT');
            success = false;
            Screen('TextSize', window, oldTextSize);
            return;
        end
        
        status = Eyelink('CheckRecording');
        if status ~= 0
            Eyelink('Message', 'FIXATION_CHECK_RECORDING_ERROR');
            break;
        end
        
        in_roi=false;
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
                stamp=double(evt.time);
                if stamp>last && isfinite(pa) && pa>0 && x~=MISSING_DATA_VAL && y~=MISSING_DATA_VAL
                    in_roi=hypot(x-xcenter,y-ycenter)<=fixeyelength/2;
                    if stamp-last>50, first=NaN; end
                end
                last=stamp;
            end
        end
        
        Screen('FillRect', window, [128 128 128]);
        armLen = 26;
        crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                       ycenter, ycenter, ycenter-armLen, ycenter+armLen];
        if in_roi
            Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
            Screen('TextSize',window,22);
             DrawFormattedText(window, double(sprintf('请保持注视')), ...
             'center', ycenter + 100, [0 0 0]);
        else
            Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
            Screen('TextSize', window, 22);
            DrawFormattedText(window, double('请注视屏幕中央的十字'), 'center', ycenter + 100, [0 0 0]);
        end
       
        
        Screen('Flip', window);
        debugV3('capture',window,sprintf('fixation_inROI%d',in_roi));
        
        if in_roi
            if isnan(first), first=last; end
            if last-first >= 1000*fixation_duration
                success=true;
                Eyelink('Message','FIXATION_CHECK_SUCCESS');
                Screen('TextSize', window, oldTextSize);
                return;
            end
        else
            first=NaN;
        end
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown && keyCode(KbName('ESCAPE'))
            error('Experiment:UserAbort','ESC');
        elseif keyIsDown && keyCode(P_key)
            recalibrated=true;
            Screen('TextSize', window, oldTextSize);
            return;
        end
        
        WaitSecs(0.001);
    end
    success = false;
    Screen('TextSize', window, oldTextSize);
end
