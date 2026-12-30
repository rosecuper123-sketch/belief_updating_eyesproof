function aborted = runBlockDriftCorrection( ...
    window, Rect, textColor, textSize, el, P_key, stageLabel, messageTag)
% V3.3.1: narrow mid-block drift cancellation fix only.
% ESC here skips drift; it is not an experiment-abort request.
% Keep the caller's original signature and trial loop.
aborted = false;
if nargin<8, messageTag='DRIFT'; end

lines = {
    ['接下来进入', stageLabel]
    '为保证后续眼动记录稳定，现在进行一次漂移校正。'
    '请保持头部不动，并注视屏幕中央位置。'
    '主试确认后，按空格开始漂移校正。'
    };

if ~showDriftPrompt(window, Rect, textColor, textSize, lines, el, P_key, messageTag)
    driftNote([messageTag '_DRIFT_CORR_SKIPPED_BEFORE_START']);
    % No SDK call at all when skipped from the prompt.
    return;
end

driftMessage([messageTag '_DRIFT_CORR_START']);
Screen('FillRect', window, [128 128 128]);
Screen('Flip', window);

% The normal PTB wrapper uses this same synchronous SDK call (dtype=1).
% Call it ONCE: the wrapper may loop on ESC even with allowsetup=0.
% allow_setup=0 makes Escape terminate drift instead of re-entering setup.
% Do not use V3.4 asynchronous start/result polling or mode-reset commands.
result = NaN;
driftNote([messageTag '_DRIFT_NATIVE_BEGIN']);
try
    result = Eyelink('DriftCorrStart', round(Rect(3)/2), ...
        round(Rect(4)/2), 1, 1, 0);
    if ~isnumeric(result) || ~isscalar(result), result=NaN; end
    driftNote(sprintf('%s_DRIFT_NATIVE_RETURN status=%g',messageTag,result));
catch driftErr
    driftNote([messageTag '_DRIFT_NATIVE_EXCEPTION: ' driftErr.message]);
    fprintf(2,'Drift correction call returned an error: %s\n',driftErr.message);
end

% Never recurse into auto-setup or retry. The next trial still has the V3.3
% StartRecording and central gaze gate; an unsuccessful drift is not a pass.
% Release Escape before returning, so WaitFixation does not see it as abort.
releaseKeys(P_key);
Screen('FillRect', window, [128 128 128]);
Screen('Flip', window);

if result==0
    driftNote([messageTag '_DRIFT_CORR_ACCEPTED']);
    % Diagnostic marker only: catch the previously observed Message error.
    driftMessage([messageTag '_DRIFT_CORR_END']);
else
    driftNote(sprintf('%s_DRIFT_CORR_NOT_ACCEPTED (status=%g)',messageTag,result));
    % Do not issue more SDK calls after a cancelled/failed native operation.
    % An ordinary Escape/terminate return can immediately resume the task;
    % an unexpected result requires the experimenter to check Host first.
    if ~ismember(result,[27,32767])
        Screen('FillRect',window,[128 128 128]);
        DrawFormattedText(window,double('漂移校正未完成，请主试检查设备后按Esc继续。'), ...
            'center','center',textColor);
        Screen('Flip',window);
        while true
            [~,~,keys]=KbCheck;
            if keys(KbName('ESCAPE')), break; end
            WaitSecs(.01);
        end
        releaseKeys(P_key);
        Screen('FillRect',window,[128 128 128]);
        Screen('Flip',window);
        driftNote([messageTag '_DRIFT_FAILURE_SKIP_CONFIRMED']);
    end
    fprintf('Drift cancelled/not accepted. Next trial retains gaze check.\n');
end
end

function start = showDriftPrompt(window, Rect, textColor, textSize, lines, el, P_key, messageTag)
start = false;
while true
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    lineSpacing = round(textSize * 1.3);
    footerGap   = round(textSize * 1.8);
    totalHeight = (numel(lines) - 1) * lineSpacing + footerGap;
    startY = Rect(4) * 0.5 - totalHeight / 2;

    for idx = 1:numel(lines)
        DrawFormattedText(window, double(lines{idx}), 'center', ...
            startY + (idx - 1) * lineSpacing, textColor);
    end
    DrawFormattedText(window, double('按空格开始漂移校正，按Esc跳过'), 'center', ...
        startY + (numel(lines) - 1) * lineSpacing + footerGap, textColor);
    Screen('Flip', window);
    debugV3('capture',window,[messageTag '_drift_prompt']);
    WaitSecs(0.3);

    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown
            % Prioritize Escape if keys overlap.
            if keyCode(KbName('ESCAPE'))
                releaseKeys(P_key);
                return;
            elseif keyCode(KbName('Space'))
                releaseKeys(P_key);
                start = true;
                return;
            elseif keyCode(P_key)
                % Keep the original explicit P-key full calibration option.
                % It is never invoked automatically on a failed drift.
                releaseKeys(P_key);
                driftNote([messageTag '_MANUAL_SETUP_START']);
                try
                    EyelinkDoTrackerSetup(el);
                    driftNote([messageTag '_MANUAL_SETUP_RETURN']);
                catch ME
                    driftNote([messageTag '_MANUAL_SETUP_EXCEPTION: ' ME.message]);
                    fprintf(2,'Manual calibration returned an error: %s\n',ME.message);
                end
                releaseKeys(P_key);
                break; % redraw prompt; no recursive call and no extra KbWait
            end
        end
        WaitSecs(0.01);
    end
end
end

function releaseKeys(P_key)
% Only local keyboard polling; never contact EyeLink here.
ids = unique([KbName('ESCAPE'), KbName('Space'), P_key]);
while true
    [~,~,keys] = KbCheck;
    if ~any(keys(ids)), return; end
    WaitSecs(0.01);
end
end

function driftMessage(message)
% A cosmetic message failure has no effect on behavior or trial indexing.
try
    Eyelink('Message', message);
catch ME
    driftNote(['DRIFT_MESSAGE_ERROR ' message ': ' ME.message]);
    fprintf(2,'Optional drift marker not sent: %s\n',message);
end
end

function driftNote(message)
% Write local audit evidence even if the corresponding EDF marker fails.
try
    debugV3('meta',message);
catch ME
    fprintf(2,'Drift diagnostic log failed: %s\n',ME.message);
end
end
