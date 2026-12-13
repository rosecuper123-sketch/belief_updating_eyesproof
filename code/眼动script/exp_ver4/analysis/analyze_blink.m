function blink_results = analyze_blink(edf, trials)
% 眨眼频率分析: 逐试次眨眼统计、条件对比
%
%   blink_results = analyze_blink(edf, trials)
%
% 输入:
%   edf     - Edf2Mat 对象或 .mat 文件路径
%   trials  - extract_trials 输出的试次结构体
%
% 输出:
%   blink_results - 结构体, 含:
%       .blink_timeline - 全记录眨眼二值时程
%       .trial_stats    - 逐试次统计 (table)
%       .by_condition    - 按条件汇总 (table)

    if ischar(edf) || isstring(edf)
        data = load(edf, 'edf');
        edf = data.edf;
    end

    nTrials = numel(trials);
    if nTrials == 0
        error('trials 为空');
    end

    blinkTimeline = edf.getBlinkTimeline();
    blinkEvents = edf.Events.Eblink;

    blinkStarts = blinkEvents.start(:);
    blinkEnds = blinkEvents.end(:);
    blinkDurs = blinkEvents.duration(:);
    nBlinksTotal = numel(blinkStarts);

    sampleTime = edf.Samples.time(:);
    SR = double(edf.RawEdf.RECORDINGS(1).sample_rate);
    if isempty(SR) || SR == 0, SR = 1000; end

    trialStats = cell(nTrials, 1);

    for i = 1:nTrials
        tr = trials(i);
        if isnan(tr.t_start) || isnan(tr.t_end)
            continue;
        end

        tStart_ms = sampleTime(tr.t_start);
        tEnd_ms = sampleTime(tr.t_end);

        % 试次窗内的眨眼
        inTrial = blinkStarts >= tStart_ms & blinkStarts <= tEnd_ms;
        nBlinks = sum(inTrial);

        meanBlinkDur = NaN;
        if nBlinks > 0
            meanBlinkDur = mean(blinkDurs(inTrial), 'omitnan');
        end

        % 试次时长(秒) 和 眨眼频率(次/分钟)
        trialDurSec = (tEnd_ms - tStart_ms) / 1000;
        blinkRate = NaN;
        if trialDurSec > 0
            blinkRate = nBlinks / trialDurSec * 60;
        end

        % 试次内眨眼占比
        blinkPct = sum(blinkTimeline(tr.t_start:tr.t_end)) / ...
                   max(1, numel(tr.t_start:tr.t_end)) * 100;

        trialStats{i} = table( ...
            tr.trial_id, tr.round, {tr.block_type}, nBlinks, ...
            meanBlinkDur, blinkRate, blinkPct, ...
            'VariableNames', {'trial_id','round','block_type', ...
            'n_blinks','mean_blink_dur_ms','blink_rate_per_min','blink_pct'});
    end

    blink_results.blink_timeline = blinkTimeline;
    blink_results.trial_stats = vertcat(trialStats{:});

    % ----- 按条件汇总 -----
    conds = unique(blink_results.trial_stats(:, {'round', 'block_type'}), 'rows');
    blink_results.by_condition = table();
    for c = 1:height(conds)
        r = conds.round(c);
        bt = conds.block_type{c};
        mask = blink_results.trial_stats.round == r & ...
               strcmp(blink_results.trial_stats.block_type, bt);
        sub = blink_results.trial_stats(mask, :);

        blink_results.by_condition = [blink_results.by_condition; ...
            table(r, {bt}, ...
            mean(sub.n_blinks, 'omitnan'), ...
            mean(sub.mean_blink_dur_ms, 'omitnan'), ...
            mean(sub.blink_rate_per_min, 'omitnan'), ...
            mean(sub.blink_pct, 'omitnan'), ...
            'VariableNames', {'round','block_type', ...
            'mean_n_blinks','mean_blink_dur_ms','mean_blink_rate_per_min','mean_blink_pct'})];
    end

    fprintf('眨眼分析完毕: 总计 %d 次眨眼, %.0f 试次\n', nBlinksTotal, nTrials);
end
