function aborted = runBlockDriftCorrection( ...
    window, Rect, textColor, textSize, el, P_key, stageLabel, messageTag)

aborted = false;
if nargin<8, messageTag='DRIFT'; end

lines = {
    ['接下来进入', stageLabel]
    '为保证后续眼动记录稳定，现在进行一次漂移校正。'
    '请保持头部不动，并注视屏幕中央位置。'
    '主试确认后，按空格开始漂移校正。'
    };

aborted = showDriftPrompt( ...
    window, Rect, textColor, textSize, lines, el, P_key, messageTag);

if aborted
    return;
end

if nargin >= 8 && ~isempty(messageTag)
    Eyelink('Message', sprintf('%s_DRIFT_CORR_START', messageTag));
end

Screen('FillRect', window, [128 128 128]);
Screen('Flip', window);

try
    try
        % 在屏幕中央执行漂移校正
        EyelinkDoDriftCorrection( ...
            el, ...
            round(Rect(3) / 2), ...
            round(Rect(4) / 2), ...
            1, ...
            1);
    catch
        % 某些 EyeLink/PTB 版本只接受默认参数
        EyelinkDoDriftCorrection(el);
    end

catch driftErr
    warning( ...
        '漂移校正失败（%s），将改为执行完整眼动校准。', ...
        driftErr.message);

    EyelinkDoTrackerSetup(el);
    KbWait;
end

Screen('FillRect', window, [128 128 128]);
Screen('Flip', window);

if nargin >= 8 && ~isempty(messageTag)
    Eyelink('Message', sprintf('%s_DRIFT_CORR_END', messageTag));
end

end


function aborted = showDriftPrompt( ...
    window, Rect, textColor, textSize, lines, el, P_key, messageTag)

aborted = false;

Screen('FillRect', window, [128 128 128]);
Screen('TextSize', window, textSize);

lineSpacing = round(textSize * 1.3);
footerGap   = round(textSize * 1.8);

totalHeight = ...
    (numel(lines) - 1) * lineSpacing + footerGap;

startY = Rect(4) * 0.5 - totalHeight / 2;

for idx = 1:numel(lines)
    DrawFormattedText( ...
        window, ...
        double(lines{idx}), ...
        'center', ...
        startY + (idx - 1) * lineSpacing, ...
        textColor);
end

DrawFormattedText( ...
    window, ...
    double('按空格开始漂移校正'), ...
    'center', ...
    startY + (numel(lines) - 1) * lineSpacing + footerGap, ...
    textColor);

Screen('Flip', window);
debugV3('capture',window,[messageTag '_drift_prompt']);
WaitSecs(0.3);

while true
    [keyIsDown, ~, keyCode] = KbCheck;

    if keyIsDown
        if keyCode(KbName('Space'))
            break;

        elseif keyCode(KbName('ESCAPE'))
            sca;
            aborted = true;
            return;

        elseif keyCode(P_key)
            % 按 P 重新进入完整校准界面
            EyelinkDoTrackerSetup(el);
            KbWait;

            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);

            aborted = showDriftPrompt( ...
                window, Rect, textColor, textSize, lines, el, P_key, messageTag);

            return;
        end
    end

    WaitSecs(0.01);
end

end