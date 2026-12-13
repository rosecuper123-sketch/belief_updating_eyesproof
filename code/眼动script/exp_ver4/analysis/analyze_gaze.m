function gaze_results = analyze_gaze(edf, trials, varargin)
% 眼动轨迹分析: 注视、眼跳、热图
%
%   gaze_results = analyze_gaze(edf, trials)
%   gaze_results = analyze_gaze(edf, trials, 'phase', 'stimulus')
%
% 输入:
%   edf     - Edf2Mat 对象或 .mat 文件路径
%   trials  - extract_trials 输出的试次结构体
%   phase   - 分析阶段: 'full'(全试次), 'stimulus'(刺激期), 'feedback'(反馈期)
%             默认 'stimulus'
%
% 输出:
%   gaze_results - 结构体, 含:
%       .fixations      - 所有注视点 [start, end, dur, posX, posY, pupil]
%       .saccades       - 所有眼跳 [start, end, dur, posX, posY, amp, pvel]
%       .trial_stats    - 逐试次统计表 (table)
%       .heatmap_data   - 注视热图矩阵
%       .by_condition   - 按条件分组的汇总统计

    p = inputParser;
    p.addParameter('phase', 'stimulus', @(x)ismember(x, {'full','stimulus','feedback','fixation'}));
    p.parse(varargin{:});
    phase = p.Results.phase;

    if ischar(edf) || isstring(edf)
        data = load(edf, 'edf');
        edf = data.edf;
    end

    nTrials = numel(trials);
    if nTrials == 0
        error('trials 为空');
    end

    % ----- 提取所有注视和眼跳事件 -----
    fixEvents = edf.Events.Efix;
    sacEvents = edf.Events.Esacc;
    blinkEvents = edf.Events.Eblink;

    fx_start = fixEvents.start(:);
    fx_end = fixEvents.end(:);
    fx_dur = fixEvents.duration(:);
    fx_x = fixEvents.posX(:);
    fx_y = fixEvents.posY(:);
    fx_pupil = fixEvents.pupilSize(:);

    sx_start = sacEvents.start(:);
    sx_end = sacEvents.end(:);
    sx_dur = sacEvents.duration(:);
    sx_x1 = sacEvents.posX(:);
    sx_y1 = sacEvents.posY(:);
    sx_x2 = sacEvents.posXend(:);
    sx_y2 = sacEvents.posYend(:);
    sx_amp = sacEvents.hypot(:);
    sx_pvel = sacEvents.pvel(:);

    % ----- 逐试次统计 -----
    trialStats = cell(nTrials, 1);
    for i = 1:nTrials
        tr = trials(i);
        [tStart, tEnd] = getPhaseWindow(tr, phase);

        if isnan(tStart), tStart = tr.t_start; end
        if isnan(tEnd), tEnd = tr.t_end; end

        tStart_ms = edf.Samples.time(tStart);
        tEnd_ms = edf.Samples.time(tEnd);

        % 注视点筛选(注视结束在窗内)
        fixMask = fx_end >= tStart_ms & fx_end <= tEnd_ms;
        % 眼跳筛选(眼跳开始或结束在窗内)
        sacMask = (sx_start >= tStart_ms & sx_start <= tEnd_ms) | ...
                  (sx_end >= tStart_ms & sx_end <= tEnd_ms);

        nFix = sum(fixMask);
        nSac = sum(sacMask);

        avgFixDur = NaN;
        if nFix > 0, avgFixDur = mean(fx_dur(fixMask)); end

        avgSacAmp = NaN;
        if nSac > 0, avgSacAmp = mean(sx_amp(sacMask)); end

        avgSacPvel = NaN;
        if nSac > 0, avgSacPvel = mean(sx_pvel(sacMask)); end

        % 注视位置分散度
        fixStdX = NaN;
        fixStdY = NaN;
        if nFix > 1
            fixStdX = std(fx_x(fixMask), 'omitnan');
            fixStdY = std(fx_y(fixMask), 'omitnan');
        end

        trialStats{i} = table( ...
            tr.trial_id, tr.round, {tr.block_type}, nFix, nSac, ...
            avgFixDur, avgSacAmp, avgSacPvel, fixStdX, fixStdY, ...
            'VariableNames', {'trial_id','round','block_type','n_fixations','n_saccades', ...
            'avg_fix_dur_ms','avg_sac_amp_deg','avg_sac_pvel','fix_std_x','fix_std_y'});
    end

    gaze_results.trial_stats = vertcat(trialStats{:});

    % ----- 注视热图(跨全部试次) -----
    if nTrials > 0
        [gaze_results.heatmap_data, ~, gaze_results.heatmap_range] = edf.heatmap();
    else
        gaze_results.heatmap_data = [];
        gaze_results.heatmap_range = [];
    end

    % ----- 按条件汇总 -----
    conds = unique(gaze_results.trial_stats(:, {'round', 'block_type'}), 'rows');
    gaze_results.by_condition = table();
    for c = 1:height(conds)
        r = conds.round(c);
        bt = conds.block_type{c};
        mask = gaze_results.trial_stats.round == r & ...
               strcmp(gaze_results.trial_stats.block_type, bt);
        sub = gaze_results.trial_stats(mask, :);

        gaze_results.by_condition = [gaze_results.by_condition; ...
            table(r, {bt}, ...
            mean(sub.n_fixations, 'omitnan'), ...
            mean(sub.n_saccades, 'omitnan'), ...
            mean(sub.avg_fix_dur_ms, 'omitnan'), ...
            mean(sub.avg_sac_amp_deg, 'omitnan'), ...
            mean(sub.avg_sac_pvel, 'omitnan'), ...
            mean(sub.fix_std_x, 'omitnan'), ...
            mean(sub.fix_std_y, 'omitnan'), ...
            'VariableNames', {'round','block_type','mean_n_fix','mean_n_sac', ...
            'mean_fix_dur_ms','mean_sac_amp_deg','mean_sac_pvel','mean_fix_std_x','mean_fix_std_y'}));
    end

    fprintf('注视分析完毕: %.0f 试次, %.0f 注视点, %.0f 眼跳\n', ...
        nTrials, sum(gaze_results.trial_stats.n_fixations), ...
        sum(gaze_results.trial_stats.n_saccades));
end

function [tStart, tEnd] = getPhaseWindow(tr, phase)
    switch phase
        case 'full'
            tStart = tr.t_start;
            tEnd = tr.t_end;
        case 'stimulus'
            tStart = tr.stimulus_onset;
            tEnd = tr.response_time;
            if isnan(tEnd), tEnd = tr.iti_onset; end
            if isnan(tEnd), tEnd = tr.t_end; end
        case 'feedback'
            tStart = tr.feedback_onset;
            tEnd = tr.iti_onset;
        case 'fixation'
            tStart = tr.fix_onset;
            tEnd = tr.stimulus_onset;
        otherwise
            tStart = tr.t_start;
            tEnd = tr.t_end;
    end
end
