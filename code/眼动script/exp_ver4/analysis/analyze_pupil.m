function pupil_results = analyze_pupil(edf, trials)
% 瞳孔大小分析: 基线校正、条件对比、逐试次时程
%
%   pupil_results = analyze_pupil(edf, trials)
%
% 输入:
%   edf     - Edf2Mat 对象或 .mat 文件路径
%   trials  - extract_trials 输出的试次结构体
%
% 输出:
%   pupil_results - 结构体, 含:
%       .trial_epochs  - 逐试次瞳孔时程 (cell, nTrials x 1)
%       .trial_stats   - 逐试次统计 (table)
%       .by_condition   - 按条件汇总 (table)
%       .grand_avg     - 总平均时程 (struct: time, pupil, se)

    if ischar(edf) || isstring(edf)
        data = load(edf, 'edf');
        edf = data.edf;
    end

    nTrials = numel(trials);
    if nTrials == 0
        error('trials 为空');
    end

    pupilRaw = edf.Samples.pupilSize(:);
    sampleTime = edf.Samples.time(:);

    % 获取眨眼时程用于插值标记
    blinkTimeline = edf.getBlinkTimeline();

    BASELINE_MS = 200;  % 刺激前基线时长(ms)
    EPOCH_MS = 3000;    % 刺激后分析时长(ms)
    SR = double(edf.RawEdf.RECORDINGS(1).sample_rate);
    if isempty(SR) || SR == 0, SR = 1000; end

    baselineSamples = round(BASELINE_MS / 1000 * SR);
    epochSamples = round(EPOCH_MS / 1000 * SR);

    trialEpochs = cell(nTrials, 1);
    trialStats = cell(nTrials, 1);

    for i = 1:nTrials
        tr = trials(i);
        if isnan(tr.stimulus_onset)
            continue;
        end

        % 刺激起始采样点
        stimIdx = tr.stimulus_onset;
        if isnan(stimIdx), continue; end

        % 截取窗口: [基线, 反应期]
        winStart = max(1, stimIdx - baselineSamples);
        winEnd = min(numel(pupilRaw), stimIdx + epochSamples);

        epochPupil = double(pupilRaw(winStart:winEnd));
        epochTime = double(sampleTime(winStart:winEnd));
        epochBlink = blinkTimeline(winStart:winEnd);

        % 标记眨眼区间的瞳孔为NaN
        epochPupil(epochBlink == 1) = NaN;

        % 线性插值填补NaN(不含首尾)
        nanMask = isnan(epochPupil);
        if any(nanMask) && ~all(nanMask)
            x = 1:numel(epochPupil);
            epochPupil(nanMask) = interp1(x(~nanMask), epochPupil(~nanMask), x(nanMask), 'linear');
        end

        % 基线: 刺激前 BASELINE_MS 的均值
        blEnd = min(baselineSamples, numel(epochPupil));
        baselineVal = mean(epochPupil(1:blEnd), 'omitnan');

        % 基线校正: 百分比变化
        if baselineVal > 0
            epochPupilPC = (epochPupil - baselineVal) / baselineVal * 100;
        else
            epochPupilPC = epochPupil - baselineVal;
        end

        % 时间轴(以刺激开始为0)
        t0 = sampleTime(stimIdx);
        epochTimeRel = (epochTime - t0)';

        trialEpochs{i} = struct('time', epochTimeRel, 'pupil', epochPupilPC);

        % 统计量: 刺激后0-3000ms均值
        postOnsetMask = epochTimeRel >= 0 & epochTimeRel <= EPOCH_MS;
        postMean = mean(epochPupilPC(postOnsetMask), 'omitnan');
        postMax = max(epochPupilPC(postOnsetMask));
        postMin = min(epochPupilPC(postOnsetMask));

        trialStats{i} = table( ...
            tr.trial_id, tr.round, {tr.block_type}, baselineVal, postMean, postMax, postMin, ...
            'VariableNames', {'trial_id','round','block_type', ...
            'baseline_pupil','post_stim_mean_pc','post_stim_max_pc','post_stim_min_pc'});
    end

    pupil_results.trial_epochs = trialEpochs;
    pupil_results.trial_stats = vertcat(trialStats{:});

    % ----- 按条件汇总 -----
    conds = unique(pupil_results.trial_stats(:, {'round', 'block_type'}), 'rows');
    pupil_results.by_condition = table();
    for c = 1:height(conds)
        r = conds.round(c);
        bt = conds.block_type{c};
        mask = pupil_results.trial_stats.round == r & ...
               strcmp(pupil_results.trial_stats.block_type, bt);
        sub = pupil_results.trial_stats(mask, :);
        pupil_results.by_condition = [pupil_results.by_condition; ...
            table(r, {bt}, ...
            mean(sub.baseline_pupil, 'omitnan'), ...
            mean(sub.post_stim_mean_pc, 'omitnan'), ...
            mean(sub.post_stim_max_pc, 'omitnan'), ...
            'VariableNames', {'round','block_type', ...
            'mean_baseline','mean_post_stim_pc','mean_peak_pc'})];
    end

    % ----- 总平均时程 -----
    maxLen = 0;
    for i = 1:nTrials
        if ~isempty(trialEpochs{i})
            maxLen = max(maxLen, numel(trialEpochs{i}.pupil));
        end
    end
    allEpochs = NaN(nTrials, maxLen);
    for i = 1:nTrials
        if ~isempty(trialEpochs{i})
            n = numel(trialEpochs{i}.pupil);
            allEpochs(i, 1:n) = trialEpochs{i}.pupil;
        end
    end
    grandAvg = mean(allEpochs, 1, 'omitnan');
    grandSE = std(allEpochs, 0, 1, 'omitnan') ./ sqrt(sum(~isnan(allEpochs), 1));

    if ~isempty(trialEpochs{1})
        tAxis = trialEpochs{1}.time;
        if numel(tAxis) > maxLen
            tAxis = tAxis(1:maxLen);
        elseif numel(tAxis) < maxLen
            tAxis(maxLen) = tAxis(end);
        end
        pupil_results.grand_avg = struct('time', tAxis, 'pupil', grandAvg, 'se', grandSE);
    else
        pupil_results.grand_avg = struct('time', [], 'pupil', [], 'se', []);
    end

    fprintf('瞳孔分析完毕: %.0f 试次, 基线窗口 %dms\n', nTrials, BASELINE_MS);
end
