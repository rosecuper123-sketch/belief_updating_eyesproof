function msgStruct = parse_messages(edf)
% 解析 EDF 消息为结构化表格, 便于后续筛选和分析
%
%   msgStruct = parse_messages(edf)
%
% 输出表包含列: time, info, trial_id, type, round

    if ischar(edf) || isstring(edf)
        data = load(edf, 'edf');
        edf = data.edf;
    end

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

    n = numel(msgTimes);
    trialID = NaN(n, 1);
    round = NaN(n, 1);
    msgType = cell(n, 1);

    for i = 1:n
        for r = 1:nRecs
            if msgTimes(i) >= recStarts(r) && msgTimes(i) <= recEnds(r)
                round(i) = r;
                break;
            end
        end
    end

    for i = 1:n
        msg = msgInfos{i};

        tok = regexp(msg, '^TRIALID\s+(\d+)$', 'tokens', 'once');
        if ~isempty(tok)
            trialID(i) = str2double(tok{1});
            msgType{i} = 'TRIALID';
            continue;
        end

        if contains(msg, 'RECALIBRATED')
            msgType{i} = 'RECALIBRATED';
        elseif contains(msg, 'FIXATION_TIMEOUT')
            msgType{i} = 'FIXATION_TIMEOUT';
        elseif contains(msg, 'FIX_ONSET')
            msgType{i} = 'FIX_ONSET';
        elseif strcmp(msg, 'STIMULUS_ONSET')
            msgType{i} = 'STIMULUS_ONSET';
        elseif strcmp(msg, 'RESPONSE_MADE')
            msgType{i} = 'RESPONSE_MADE';
        elseif contains(msg, 'EXPECTANCY_ONSET')
            msgType{i} = 'EXPECTANCY_ONSET';
        elseif contains(msg, 'FB_ONSET_SCORE')
            msgType{i} = 'FB_ONSET_SCORE';
        elseif contains(msg, 'ITI_ONSET')
            msgType{i} = 'ITI_ONSET';
        elseif contains(msg, 'RESP_')
            msgType{i} = 'RESPONSE';
        elseif contains(msg, 'CHOOSENAME_PHASE')
            msgType{i} = 'CHOOSENAME_START';
        elseif contains(msg, 'MACHINE_SELECTED')
            msgType{i} = 'MACHINE_SELECTED';
        elseif contains(msg, 'FIXATION_CHECK')
            msgType{i} = 'FIXATION_CHECK';
        else
            msgType{i} = 'OTHER';
        end
    end

    msgStruct = table(msgTimes, msgInfos, trialID, round, msgType, ...
        'VariableNames', {'time', 'info', 'trial_id', 'round', 'type'});
end
