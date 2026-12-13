function trials = extract_trials(edf)
% 从 EDF 消息中解析并切分试次
%
%   trials = extract_trials(edf)
%
% 输入:
%   edf     - Edf2Mat 对象或 .mat 文件路径(含 edf 变量)
%
% 输出:
%   trials  - 结构体数组 (1 × nTrials), 每项包含:
%       .trial_id       - 试次编号 (TRIALID)
%       .round          - 实验轮次 (1 或 2)
%       .block_type     - 'noresponse' 或 'response'
%       .t_start        - 试次开始采样索引
%       .t_end          - 试次结束采样索引 (ITI_ONSET)
%       .fix_onset      - 注视点出现时间(采样索引)
%       .stimulus_onset - 刺激出现时间(采样索引)
%       .response_time  - 按键反应时间(采样索引, 可能为空)
%       .expectancy_onset - 期望评定开始(采样索引, 仅response)
%       .feedback_onset - 反馈开始(采样索引, 仅response)
%       .iti_onset      - ITI开始(采样索引)
%       .score          - 反馈得分(仅response, NaN 表示无)
%       .bet_choice     - 投注选择(仅noresponse, NaN 表示无)
%       .recalibrated   - 是否重新校准
%       .fix_timeout    - 注视点阶段是否超时

    if ischar(edf) || isstring(edf)
        data = load(edf, 'edf');
        edf = data.edf;
    end
    assert(isa(edf, 'Edf2Mat'), '输入必须是 Edf2Mat 对象');

    msgs = edf.Events.Messages;
    msgTimes = msgs.time(:);
    msgInfos = msgs.info(:);

    recs = edf.RawEdf.RECORDINGS;
    recStarts = double([recs([recs.state] == edf.RECORDING_STATES.START).time])';
    recEnds = double([recs([recs.state] == edf.RECORDING_STATES.END).time])';

    nRecs = min(numel(recStarts), numel(recEnds));
    if nRecs == 0
        nRecs = 1;
        recStarts = min(edf.Samples.time);
        recEnds = max(edf.Samples.time);
    end

    trialPattern = '^TRIALID\s+(\d+)$';

    trials = [];
    trialCount = 0;

    for r = 1:nRecs
        recMask = msgTimes >= recStarts(r) & msgTimes <= recEnds(r);
        rMsgTimes = msgTimes(recMask);
        rMsgInfos = msgInfos(recMask);

        trialStarts = find(~cellfun(@isempty, regexp(rMsgInfos, trialPattern, 'once')));
        nTrialsThisRec = numel(trialStarts);

        for t = 1:nTrialsThisRec
            idxStart = trialStarts(t);
            idxEnd = min(idxStart + 50, numel(rMsgInfos));  % 最多向后扫描50条消息

            trialInfo = struct();
            trialInfo.round = r;
            trialInfo.recalibrated = false;
            trialInfo.fix_timeout = false;
            trialInfo.block_type = '';
            trialInfo.trial_id = NaN;
            trialInfo.t_start = NaN;
            trialInfo.t_end = NaN;
            trialInfo.fix_onset = NaN;
            trialInfo.stimulus_onset = NaN;
            trialInfo.response_time = NaN;
            trialInfo.expectancy_onset = NaN;
            trialInfo.feedback_onset = NaN;
            trialInfo.iti_onset = NaN;
            trialInfo.score = NaN;
            trialInfo.bet_choice = NaN;

            for mi = idxStart:idxEnd
                msg = rMsgInfos{mi};
                mt = rMsgTimes(mi);

                tok = regexp(msg, '^TRIALID\s+(\d+)$', 'tokens', 'once');
                if ~isempty(tok)
                    trialInfo.trial_id = str2double(tok{1});
                    continue;
                end

                if contains(msg, 'RECALIBRATED')
                    trialInfo.recalibrated = true;
                    continue;
                end
                if contains(msg, 'FIXATION_TIMEOUT')
                    trialInfo.fix_timeout = true;
                    continue;
                end

                tok = regexp(msg, '^(NORES|RES)_TRIAL_\d+_FIX_ONSET$', 'tokens', 'once');
                if ~isempty(tok)
                    trialInfo.fix_onset = findSampleIndex(edf, mt);
                    if strcmp(tok{1}, 'NORES')
                        trialInfo.block_type = 'noresponse';
                    else
                        trialInfo.block_type = 'response';
                    end
                    continue;
                end

                if strcmp(msg, 'STIMULUS_ONSET')
                    trialInfo.stimulus_onset = findSampleIndex(edf, mt);
                    continue;
                end

                if strcmp(msg, 'RESPONSE_MADE')
                    if isnan(trialInfo.response_time)
                        trialInfo.response_time = findSampleIndex(edf, mt);
                    end
                    continue;
                end

                tok = regexp(msg, '^NORES_TRIAL_\d+_RESP_(\d+)$', 'tokens', 'once');
                if ~isempty(tok)
                    trialInfo.bet_choice = str2double(tok{1});
                    continue;
                end

                tok = regexp(msg, '^RES_TRIAL_\d+_EXPECTANCY_ONSET$', 'tokens', 'once');
                if ~isempty(tok)
                    trialInfo.expectancy_onset = findSampleIndex(edf, mt);
                    continue;
                end

                tok = regexp(msg, '^RES_TRIAL_\d+_FB_ONSET_SCORE_(-?\d+)$', 'tokens', 'once');
                if ~isempty(tok)
                    trialInfo.feedback_onset = findSampleIndex(edf, mt);
                    trialInfo.score = str2double(tok{1});
                    continue;
                end

                tok = regexp(msg, '^(NORES|RES)_TRIAL_\d+_ITI_ONSET$', 'tokens', 'once');
                if ~isempty(tok)
                    trialInfo.iti_onset = findSampleIndex(edf, mt);
                    break;  % 试次结束, 停止扫描
                end
            end

            if isnan(trialInfo.trial_id) || isnan(trialInfo.fix_onset)
                continue;
            end

            trialInfo.t_start = findSampleIndex(edf, rMsgTimes(idxStart));
            if isnan(trialInfo.iti_onset)
                trialInfo.t_end = trialInfo.t_start; % fallback
            else
                trialInfo.t_end = trialInfo.iti_onset;
            end

            trialCount = trialCount + 1;
            if trialCount == 1
                trials = trialInfo;
            else
                trials(trialCount) = trialInfo;
            end
        end
    end

    if trialCount == 0
        warning('未提取到任何试次');
    else
        fprintf('提取到 %d 个试次 (Round 1: %d, Round 2: %d)\n', ...
            trialCount, sum([trials.round] == 1), sum([trials.round] == 2));
    end
end

function idx = findSampleIndex(edf, t)
    [~, idx] = min(abs(double(edf.Samples.time) - t));
    if abs(double(edf.Samples.time(idx)) - t) > 10
        idx = NaN;
    end
end
