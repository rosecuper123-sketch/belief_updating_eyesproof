
function results = run_eyelink_workflow_v5(dataDir, edfmexDir, outputDir)
%RUN_EYELINK_WORKFLOW_V5 Convert EDF files into raw CSV/MAT exports plus QC tables.
% MATLAB layer is intentionally conservative: no interpolation, filtering, or
% baseline correction is applied here. Python owns preprocessing and analysis.

    converterVersion = 'run_eyelink_workflow_v5_eye_events_segments_v3_attempts';
    saveRawEdfMat = false;
    saveFullWorkspace = false;
    scriptDir = fileparts(mfilename('fullpath'));
    analysisDir = fileparts(scriptDir);
    projectDir = fileparts(analysisDir);
    if nargin < 1 || isempty(dataDir)
        dataDir = fullfile(analysisDir, 'data_eye');
    end
    if nargin < 2 || isempty(edfmexDir)
        edfmexDir = fullfile(projectDir, 'edfmex');
    end
    if nargin < 3 || isempty(outputDir)
        outputDir = fullfile(analysisDir, 'derivatives');
    end

    assert(exist(dataDir, 'dir') == 7, 'Data directory not found: %s', dataDir);
    assert(exist(edfmexDir, 'dir') == 7, 'edfmex directory not found: %s', edfmexDir);
    if exist(outputDir, 'dir') ~= 7
        mkdir(outputDir);
    end
    addpath(edfmexDir);

    stageRoot = fullfile(tempdir, 'eyelink_ascii_stage');
    if exist(stageRoot, 'dir') ~= 7
        mkdir(stageRoot);
    end

    edfFiles = dir(fullfile(dataDir, '*.edf'));
    assert(~isempty(edfFiles), 'No EDF files found in: %s', dataDir);
    fileTables = cell(numel(edfFiles), 1);
    trialTables = cell(numel(edfFiles), 1);

    fprintf('Found %d EDF file(s) in %s\n', numel(edfFiles), dataDir);
    fprintf('Using ASCII staging directory: %s\n', stageRoot);

    for iFile = 1:numel(edfFiles)
        srcFile = fullfile(dataDir, edfFiles(iFile).name);
        [~, baseName] = fileparts(srcFile);
        subjectOutDir = fullfile(outputDir, baseName);
        if exist(subjectOutDir, 'dir') ~= 7
            mkdir(subjectOutDir);
        end
        asciiSubjectDir = fullfile(stageRoot, baseName);
        if exist(asciiSubjectDir, 'dir') ~= 7
            mkdir(asciiSubjectDir);
        end
        stagedEdf = fullfile(asciiSubjectDir, [baseName '.edf']);
        copyfile(srcFile, stagedEdf, 'f');
        fprintf('\n[%d/%d] Converting %s\n', iFile, numel(edfFiles), edfFiles(iFile).name);

        edf = [];
        msgTable = empty_message_table();
        pupilTable = empty_pupil_table();
        trialTable = empty_trial_table();
        blinkTable = empty_blink_table();
        fixationTable = empty_fixation_table();
        saccadeTable = empty_saccade_table();
        segmentTable = empty_segment_table();
        eyeData = empty_eye_data();
        conversionStatus = 'success';
        conversionError = '';

        try
            fprintf('  - Edf2Mat import start\n');
            edf = Edf2Mat(stagedEdf);
            fprintf('  - Edf2Mat import done\n');
            if saveRawEdfMat
                fprintf('  - Saving raw Edf2Mat MAT file\n');
                edf.save();
            end
            fprintf('  - Validating EDF object\n');
            validate_edf_struct(edf);
            fprintf('  - Exporting messages\n');
            msgTable = messages_to_table(edf.Events.Messages);
            fprintf('  - Selecting recorded eye and sample vectors\n');
            eyeData = select_recorded_eye_samples(edf, msgTable);
            fprintf('  - Detecting recording segments\n');
            segmentTable = recording_segments_to_table(eyeData.time);
            fprintf('  - Building sample table (%d samples)\n', numel(eyeData.time));
            pupilTable = pupil_samples_to_table(edf, edfFiles(iFile).name, eyeData);
            fprintf('  - Reconstructing trials\n');
            trialTable = build_trial_table(edf, edfFiles(iFile).name, eyeData, segmentTable);
            fprintf('  - Exporting blink/fixation/saccade events\n');
            blinkTable = blink_events_to_table(edf, edfFiles(iFile).name, eyeData, trialTable);
            fixationTable = generic_event_table(edf, edfFiles(iFile).name, 'Efix', eyeData.recorded_eye);
            saccadeTable = generic_event_table(edf, edfFiles(iFile).name, 'Esacc', eyeData.recorded_eye);
            fprintf('  - Adding trial-level QC\n');
            trialTable = add_trial_event_qc(trialTable, eyeData, segmentTable, blinkTable);

            stagedMat = fullfile(asciiSubjectDir, [baseName '.mat']);
            if saveRawEdfMat && exist(stagedMat, 'file') == 2
                copyfile(stagedMat, fullfile(subjectOutDir, [baseName '.mat']), 'f');
            end
            if saveFullWorkspace
                fprintf('  - Saving full workspace MAT\n');
                save(fullfile(subjectOutDir, [baseName '_workspace.mat']), 'edf', 'trialTable', 'pupilTable', 'blinkTable', 'fixationTable', 'saccadeTable', 'segmentTable', '-v7.3');
            else
                conversionInfo = struct('converter_version', converterVersion, 'source_file', edfFiles(iFile).name, 'n_samples', numel(eyeData.time), 'n_trials', height(trialTable));
                save(fullfile(subjectOutDir, [baseName '_conversion_info.mat']), 'conversionInfo');
            end
        catch ME
            conversionStatus = 'failed';
            conversionError = ME.message;
            warning('run_eyelink_workflow_v5:ConversionFailed', 'Failed to convert %s: %s', edfFiles(iFile).name, ME.message);
            save(fullfile(subjectOutDir, [baseName '_workspace.mat']), 'conversionStatus', 'conversionError');
        end

        fprintf('  - Summarizing file\n');
        fileSummary = summarize_file(edf, edfFiles(iFile), srcFile, stagedEdf, msgTable, trialTable, pupilTable, blinkTable, segmentTable, eyeData, conversionStatus, conversionError, converterVersion);
        fileTable = struct2table(fileSummary, 'AsArray', true);
        fileTables{iFile} = fileTable;
        trialTables{iFile} = trialTable;

        fprintf('  - Writing CSV exports\n');
        write_table_utf8(fileTable, fullfile(subjectOutDir, [baseName '_file_summary.csv']));
        write_table_utf8(msgTable, fullfile(subjectOutDir, [baseName '_messages.csv']));
        write_table_utf8(pupilTable, fullfile(subjectOutDir, [baseName '_pupil_samples.csv']));
        write_table_utf8(trialTable, fullfile(subjectOutDir, [baseName '_trial_summary.csv']));
        write_table_utf8(blinkTable, fullfile(subjectOutDir, [baseName '_blink_events.csv']));
        write_table_utf8(fixationTable, fullfile(subjectOutDir, [baseName '_fixation_events.csv']));
        write_table_utf8(saccadeTable, fullfile(subjectOutDir, [baseName '_saccade_events.csv']));
        write_table_utf8(segmentTable, fullfile(subjectOutDir, [baseName '_recording_segments.csv']));
        fprintf('  - Finished %s\n', edfFiles(iFile).name);
    end

    results = struct();
    results.fileSummary = vertcat_nonempty(fileTables);
    results.trialSummary = vertcat_nonempty(trialTables);
    write_table_utf8(results.fileSummary, fullfile(outputDir, 'all_files_summary.csv'));
    write_table_utf8(results.trialSummary, fullfile(outputDir, 'all_trials_summary.csv'));
    save(fullfile(outputDir, 'eyelink_workflow_results.mat'), 'results');
    fprintf('\nWorkflow finished. Output written to %s\n', outputDir);
end

function validate_edf_struct(edf)
    assert(~isempty(edf), 'Edf2Mat returned an empty object.');
    assert(has_member(edf, 'Samples'), 'Missing Samples field.');
    assert(has_member(edf, 'Events'), 'Missing Events field.');
    assert(has_member(edf.Samples, 'time') && ~isempty(edf.Samples.time), 'Missing sample timestamps.');
    assert(has_member(edf.Events, 'Messages') && has_member(edf.Events.Messages, 'time'), 'Missing message events.');
end

function eyeData = select_recorded_eye_samples(edf, msgTable)
%SELECT_RECORDED_EYE_SAMPLES Choose a recorded eye without flattening binocular matrices.
    sampleTime = make_column(edf.Samples.time);
    nSamples = numel(sampleTime);
    pupil = orient_eye_matrix(get_sample_field(edf, 'pupilSize'), nSamples, 'pupilSize');
    posX = orient_eye_matrix(get_sample_field(edf, 'posX'), nSamples, 'posX');
    posY = orient_eye_matrix(get_sample_field(edf, 'posY'), nSamples, 'posY');
    nEyes = max([size(pupil, 2), size(posX, 2), size(posY, 2)]);
    pupil = pad_eye_columns(pupil, nSamples, nEyes);
    posX = pad_eye_columns(posX, nSamples, nEyes);
    posY = pad_eye_columns(posY, nSamples, nEyes);

    valid = pupil > 0 & ~isnan(pupil);
    ratios = nan(1, max(nEyes, 2));
    for iEye = 1:nEyes
        ratios(iEye) = safe_ratio(sum(valid(:, iEye)), nSamples);
    end
    leftValid = ratios(1);
    rightValid = ratios(2);
    requested = parse_eye_used_from_messages(msgTable);
    binocularAvailable = nEyes >= 2 && leftValid > 0.05 && rightValid > 0.05;

    selectedIdx = NaN;
    source = 'single_eye_matrix';
    recordedEye = 'mono';
    if strcmp(requested,'right') && nEyes==1
        selectedIdx=1; recordedEye='right'; source='EYE_USED_message';
    elseif strcmp(requested, 'left') && nEyes >= 1
        selectedIdx = 1; recordedEye = 'left'; source = 'EYE_USED_message';
    elseif strcmp(requested, 'right') && nEyes >= 2
        selectedIdx = 2; recordedEye = 'right'; source = 'EYE_USED_message';
    elseif nEyes == 1
        selectedIdx = 1; recordedEye = 'mono'; source = 'single_eye_matrix';
    elseif leftValid >= 0.05 && (isnan(rightValid) || rightValid < 0.05)
        selectedIdx = 1; recordedEye = 'left'; source = 'only_left_valid';
    elseif rightValid >= 0.05 && (isnan(leftValid) || leftValid < 0.05)
        selectedIdx = 2; recordedEye = 'right'; source = 'only_right_valid';
    elseif binocularAvailable
        recordedEye = 'binocular_mean'; source = 'binocular_mean_no_EYE_USED';
    else
        [~, selectedIdx] = max(ratios(1:nEyes)); recordedEye = eye_label(selectedIdx); source = 'highest_valid_ratio_low_quality';
    end

    if isnan(selectedIdx)
        selectedPupil = row_nanmean(pupil);
        selectedGazeX = row_nanmean(posX);
        selectedGazeY = row_nanmean(posY);
    else
        selectedPupil = pupil(:, selectedIdx);
        selectedGazeX = posX(:, selectedIdx);
        selectedGazeY = posY(:, selectedIdx);
    end
    assert(numel(selectedPupil) == nSamples, 'Selected pupil length does not match sample time.');
    assert(numel(selectedGazeX) == nSamples, 'Selected gaze_x length does not match sample time.');
    assert(numel(selectedGazeY) == nSamples, 'Selected gaze_y length does not match sample time.');

    eyeData = struct();
    eyeData.time = sampleTime;
    eyeData.pupil_raw = make_column(selectedPupil);
    eyeData.gaze_x = make_column(selectedGazeX);
    eyeData.gaze_y = make_column(selectedGazeY);
    eyeData.pupil_zero_cleaned = clean_pupil(selectedPupil);
    eyeData.recorded_eye = recordedEye;
    eyeData.eye_selection_source = source;
    eyeData.binocular_available = binocularAvailable;
    eyeData.left_valid_ratio = leftValid;
    eyeData.right_valid_ratio = rightValid;
    eyeData.left_pupil = get_eye_col(pupil, 1);
    eyeData.right_pupil = get_eye_col(pupil, 2);
    eyeData.left_gaze_x = get_eye_col(posX, 1);
    eyeData.right_gaze_x = get_eye_col(posX, 2);
    eyeData.left_gaze_y = get_eye_col(posY, 1);
    eyeData.right_gaze_y = get_eye_col(posY, 2);
    eyeData.sample_status = optional_sample_vector(edf, {'status', 'flags'}, nSamples);
    eyeData.tracking_status = optional_sample_vector(edf, {'input', 'headTarget'}, nSamples);
    eyeData.available_status_fields = available_sample_status_fields(edf);
end

function matrix = orient_eye_matrix(raw, nSamples, fieldName)
    if isempty(raw)
        matrix = nan(nSamples, 1);
        return;
    end
    s = size(raw);
    if isvector(raw)
        if numel(raw) ~= nSamples
            error('Sample field %s has %d values, expected %d.', fieldName, numel(raw), nSamples);
        end
        matrix = reshape(double(raw), nSamples, 1);
    elseif s(1) == nSamples && (s(2) == 1 || s(2) == 2)
        matrix = double(raw);
    elseif s(2) == nSamples && (s(1) == 1 || s(1) == 2)
        matrix = double(raw');
    else
        error('Unsupported %s matrix shape: %s, nSamples=%d.', fieldName, mat2str(s), nSamples);
    end
end

function x = pad_eye_columns(x, nRows, nCols)
    if size(x, 2) < nCols
        x(:, end + 1:nCols) = NaN;
    end
    if size(x, 1) ~= nRows
        error('Eye matrix has %d rows, expected %d.', size(x, 1), nRows);
    end
end

function value = parse_eye_used_from_messages(msgTable)
    value = '';
    if isempty(msgTable) || height(msgTable) == 0
        return;
    end
    for i = 1:height(msgTable)
        text = upper(strtrim(msgTable.message{i}));
        if isempty(strfind(text, 'EYE_USED'))
            continue;
        end
        if ~isempty(strfind(text, 'LEFT'))
            value = 'left'; return;
        elseif ~isempty(strfind(text, 'RIGHT'))
            value = 'right'; return;
        elseif ~isempty(strfind(text, 'BINOCULAR'))
            value = 'binocular'; return;
        end
    end
end

function label = eye_label(idx)
    if idx == 1
        label = 'left';
    elseif idx == 2
        label = 'right';
    else
        label = sprintf('eye_%d', idx);
    end
end

function x = row_nanmean(m)
    x = nan(size(m, 1), 1);
    for i = 1:size(m, 1)
        row = m(i, :);
        row = row(~isnan(row));
        if ~isempty(row)
            x(i) = mean(row);
        end
    end
end

function x = get_eye_col(m, idx)
    if size(m, 2) >= idx
        x = make_column(m(:, idx));
    else
        x = nan(size(m, 1), 1);
    end
end

function pupilTable = pupil_samples_to_table(edf, sourceName, eyeData)
    n = numel(eyeData.time);
    if n == 0
        pupilTable = empty_pupil_table(); return;
    end
    sourceCol = repmat({sourceName}, n, 1);
    recordedEye = repmat({eyeData.recorded_eye}, n, 1);
    eyeSource = repmat({eyeData.eye_selection_source}, n, 1);
    cleaningLevel = repmat({'zero_to_nan_only'}, n, 1);
    statusFields = repmat({eyeData.available_status_fields}, n, 1);
    pupilRaw = eyeData.pupil_raw;
    pupilZeroCleaned = eyeData.pupil_zero_cleaned;
    isZeroArtifact = pupilRaw == 0;
    isExtremeArtifact = pupilRaw > 5000;
    isMissingPupil = isnan(pupilRaw);
    isMissingGaze = isnan(eyeData.gaze_x) | isnan(eyeData.gaze_y);
    pupilTable = table(sourceCol, eyeData.time, recordedEye, eyeSource, repmat(eyeData.binocular_available, n, 1), repmat(eyeData.left_valid_ratio, n, 1), repmat(eyeData.right_valid_ratio, n, 1), ...
        pupilRaw, pupilZeroCleaned, pupilZeroCleaned, cleaningLevel, eyeData.gaze_x, eyeData.gaze_y, eyeData.left_pupil, eyeData.right_pupil, eyeData.left_gaze_x, eyeData.right_gaze_x, eyeData.left_gaze_y, eyeData.right_gaze_y, ...
        isZeroArtifact, isExtremeArtifact, isMissingPupil, isMissingGaze, eyeData.sample_status, eyeData.tracking_status, statusFields, ...
        'VariableNames', {'source_file', 'time', 'recorded_eye', 'eye_selection_source', 'binocular_available', 'left_valid_ratio', 'right_valid_ratio', ...
        'pupil_size_raw', 'pupil_size_zero_cleaned', 'pupil_size_clean', 'cleaning_level', 'gaze_x', 'gaze_y', 'left_pupil_size_raw', 'right_pupil_size_raw', 'left_gaze_x', 'right_gaze_x', 'left_gaze_y', 'right_gaze_y', ...
        'is_zero_artifact', 'is_extreme_artifact', 'is_missing_pupil', 'is_missing_gaze', 'sample_status', 'tracking_status', 'available_status_fields'});
end

function segmentTable = recording_segments_to_table(sampleTime)
    sampleTime = make_column(sampleTime);
    if isempty(sampleTime)
        segmentTable = empty_segment_table(); return;
    end
    if numel(sampleTime) == 1
        segmentTable = table(1, sampleTime(1), sampleTime(1), 1, 0, NaN, NaN, 'VariableNames', {'segment_id', 'start_time', 'end_time', 'n_samples', 'duration_ms', 'median_dt_ms', 'largest_gap_ms'});
        return;
    end
    dt = diff(sampleTime);
    positiveDt = dt(dt > 0);
    medianDt = safe_median(positiveDt);
    if isnan(medianDt)
        medianDt = 1;
    end
    gapThreshold = max(5 * medianDt, 100);
    boundaries = find(dt > gapThreshold | dt <= 0);
    starts = [1; boundaries + 1];
    ends = [boundaries; numel(sampleTime)];
    nSeg = numel(starts);
    segmentId = (1:nSeg)';
    startTime = nan(nSeg, 1); endTime = nan(nSeg, 1); nSamples = nan(nSeg, 1); durationMs = nan(nSeg, 1); medDt = nan(nSeg, 1); largestGap = nan(nSeg, 1);
    for i = 1:nSeg
        idx = starts(i):ends(i);
        t = sampleTime(idx);
        d = diff(t);
        startTime(i) = t(1); endTime(i) = t(end); nSamples(i) = numel(t); durationMs(i) = t(end) - t(1); medDt(i) = safe_median(d(d > 0)); largestGap(i) = safe_max(d);
    end
    segmentTable = table(segmentId, startTime, endTime, nSamples, durationMs, medDt, largestGap, 'VariableNames', {'segment_id', 'start_time', 'end_time', 'n_samples', 'duration_ms', 'median_dt_ms', 'largest_gap_ms'});
end

function trialTable = build_trial_table(edf, sourceName, eyeData, segmentTable)
    msgTable = messages_to_table(edf.Events.Messages);
    sampleTime = eyeData.time;
    pupilRaw = eyeData.pupil_raw;
    gazeX = eyeData.gaze_x;
    gazeY = eyeData.gaze_y;
    fixStart = event_field(edf, 'Efix', 'start');
    saccStart = event_field(edf, 'Esacc', 'start');
    blinkStart = event_field(edf, 'Eblink', 'start');
    trialMask = ~cellfun('isempty', regexp(msgTable.message, '^TRIALID\s+(-?\d+)', 'once'));
    trialRows = msgTable(trialMask, :);
    nTrials = height(trialRows);
    if nTrials == 0
        trialTable = empty_trial_table(); return;
    end
    rawTrialId = nan(nTrials, 1);
    for i = 1:nTrials
        token = regexp(trialRows.message{i}, '^TRIALID\s+(-?\d+)', 'tokens', 'once');
        rawTrialId(i) = str2double(token{1});
    end
    trialSequence = (1:nTrials)';
    if numel(unique(rawTrialId)) == nTrials
        globalTrialId = rawTrialId;
    else
        globalTrialId = trialSequence;
    end
    trialStartTime = trialRows.time;
    nextStart = [trialStartTime(2:end); NaN];
    phaseLabel = repmat({'unknown'}, nTrials, 1);
    blockPhase = repmat({'unknown'}, nTrials, 1);
    blockIndex = nan(nTrials, 1); trialInBlock = nan(nTrials, 1); hasExplicitMetadata = false(nTrials, 1);
    fixOnset = nan(nTrials, 1); stimulusOnset = nan(nTrials, 1); responseMade = nan(nTrials, 1); expectancyOnset = nan(nTrials, 1); feedbackOnset = nan(nTrials, 1); itiOnset = nan(nTrials, 1); trialResult = nan(nTrials, 1);
    trialEnd = nan(nTrials, 1); trialEndSource = repmat({''}, nTrials, 1);
    trialDurationMs = nan(nTrials, 1); trialDurationSec = nan(nTrials, 1); nFix = zeros(nTrials, 1); nSacc = zeros(nTrials, 1); nBlink = zeros(nTrials, 1); blinkRate = nan(nTrials, 1);
    meanPupil = nan(nTrials, 1); medianPupil = nan(nTrials, 1); stdPupil = nan(nTrials, 1); minPupil = nan(nTrials, 1); maxPupil = nan(nTrials, 1); validPupilRatio = nan(nTrials, 1); pupilZeroRatio = nan(nTrials, 1); pupilExtremeRatio = nan(nTrials, 1); validGazeRatio = nan(nTrials, 1);
    qcMissingCoreMessages = false(nTrials, 1); qcInvalidTimeOrder = false(nTrials, 1); qcLowValidPupil = false(nTrials, 1); qcDuplicateRawTrialId = count_duplicates(rawTrialId) > 1;
    resultCode=nan(nTrials,1); attemptId=resultCode; outcome=resultCode; version=resultCode;
    for iTrial = 1:nTrials
        startTime = trialStartTime(iTrial);
        if ~isnan(nextStart(iTrial)); chunkMask = msgTable.time >= startTime & msgTable.time < nextStart(iTrial); else; chunkMask = msgTable.time >= startTime; end
        chunk = msgTable(chunkMask, :);
        resultCode(iTrial)=first_token_as_number(chunk.message,'^TRIAL_RESULT\s+(\d+)');
        attemptId(iTrial)=first_token_as_number(chunk.message,'^ATTEMPT_ID\s+(\d+)');
        version(iTrial)=first_token_as_number(chunk.message,'^VERSION\s+(\d+)');
        outcome(iTrial)=first_token_as_number(chunk.message,'^OUTCOME\s+(\d+)');
        explicitBlockIndex = first_token_as_number(chunk.message, '^BLOCK_INDEX\s+(\d+)');
        explicitBlockPhase = first_token_as_text(chunk.message, '^BLOCK_PHASE\s+(\w+)');
        explicitTrialInBlock = first_token_as_number(chunk.message, '^TRIAL_IN_BLOCK\s+(\d+)');
        if ~isnan(explicitBlockIndex) || ~isempty(explicitBlockPhase) || ~isnan(explicitTrialInBlock); hasExplicitMetadata(iTrial) = true; end
        blockIndex(iTrial) = explicitBlockIndex;
        if ~isempty(explicitBlockPhase); blockPhase{iTrial} = normalize_block_phase(explicitBlockPhase); end
        trialInBlock(iTrial) = explicitTrialInBlock;
        fixOnset(iTrial) = first_time_for_pattern(chunk, 'FIX_ONSET');
        stimulusOnset(iTrial) = first_time_for_pattern(chunk, '^STIMULUS_ONSET$');
        responseMade(iTrial) = first_time_for_pattern(chunk, '^RESPONSE_MADE$');
        expectancyOnset(iTrial) = first_time_for_pattern(chunk, 'EXPECTANCY_ONSET');
        feedbackOnset(iTrial) = first_time_for_pattern(chunk, 'FB_ONSET');
        itiOnset(iTrial) = last_time_for_pattern(chunk, 'ITI_ONSET');
        trialResult(iTrial) = first_time_for_pattern(chunk, '^TRIAL_RESULT(\s|$)');
        phaseLabel{iTrial} = infer_phase_from_chunk(chunk);
        if strcmp(blockPhase{iTrial}, 'unknown'); blockPhase{iTrial} = phaseLabel{iTrial}; end
        if ~isnan(trialResult(iTrial)); trialEnd(iTrial) = trialResult(iTrial); trialEndSource{iTrial} = 'TRIAL_RESULT'; elseif ~isnan(itiOnset(iTrial)); trialEnd(iTrial) = itiOnset(iTrial); trialEndSource{iTrial} = 'ITI_ONSET'; elseif ~isnan(nextStart(iTrial)); trialEnd(iTrial) = nextStart(iTrial) - 1; trialEndSource{iTrial} = 'NEXT_TRIAL_START'; else; trialEnd(iTrial) = safe_last(sampleTime); trialEndSource{iTrial} = 'LAST_SAMPLE'; end
        trialDurationMs(iTrial) = trialEnd(iTrial) - startTime; trialDurationSec(iTrial) = trialDurationMs(iTrial) / 1000;
        inTrial = sampleTime >= startTime & sampleTime <= trialEnd(iTrial);
        if any(inTrial)
            pupilInTrialRaw = pupilRaw(inTrial); pupilInTrial = clean_pupil(pupilInTrialRaw);
            meanPupil(iTrial) = safe_mean(pupilInTrial); medianPupil(iTrial) = safe_median(pupilInTrial); stdPupil(iTrial) = safe_std(pupilInTrial); minPupil(iTrial) = safe_min(pupilInTrial); maxPupil(iTrial) = safe_max(pupilInTrial);
            validPupilRatio(iTrial) = safe_ratio(sum(~isnan(pupilInTrial)), numel(pupilInTrial)); pupilZeroRatio(iTrial) = safe_ratio(sum(pupilInTrialRaw == 0), numel(pupilInTrialRaw)); pupilExtremeRatio(iTrial) = safe_ratio(sum(pupilInTrialRaw > 5000), numel(pupilInTrialRaw));
            validGazeRatio(iTrial) = safe_ratio(sum(~isnan(gazeX(inTrial)) & ~isnan(gazeY(inTrial))), sum(inTrial)); qcLowValidPupil(iTrial) = ~isnan(validPupilRatio(iTrial)) && validPupilRatio(iTrial) < 0.90;
        end
        nFix(iTrial) = sum(fixStart >= startTime & fixStart <= trialEnd(iTrial)); nSacc(iTrial) = sum(saccStart >= startTime & saccStart <= trialEnd(iTrial)); nBlink(iTrial) = sum(blinkStart >= startTime & blinkStart <= trialEnd(iTrial)); blinkRate(iTrial) = safe_rate(nBlink(iTrial), trialDurationSec(iTrial), 60);
        qcMissingCoreMessages(iTrial) = has_missing_core_messages(blockPhase{iTrial}, fixOnset(iTrial), stimulusOnset(iTrial), responseMade(iTrial), expectancyOnset(iTrial), feedbackOnset(iTrial), itiOnset(iTrial), trialResult(iTrial));
        qcInvalidTimeOrder(iTrial) = has_invalid_time_order(blockPhase{iTrial}, startTime, fixOnset(iTrial), stimulusOnset(iTrial), responseMade(iTrial), expectancyOnset(iTrial), feedbackOnset(iTrial), itiOnset(iTrial));
    end
    if any(~hasExplicitMetadata)
        [fallbackBlockIndex, fallbackTrialInBlock] = infer_blocks_from_phase(phaseLabel);
        blockIndex(isnan(blockIndex)) = fallbackBlockIndex(isnan(blockIndex)); trialInBlock(isnan(trialInBlock)) = fallbackTrialInBlock(isnan(trialInBlock));
        for iTrial = 1:nTrials; if strcmp(blockPhase{iTrial}, 'unknown'); blockPhase{iTrial} = phaseLabel{iTrial}; end; end
    end
    sourceCol = repmat({sourceName}, nTrials, 1); recordedEye = repmat({eyeData.recorded_eye}, nTrials, 1); eyeSource = repmat({eyeData.eye_selection_source}, nTrials, 1);
    trialTable = table(sourceCol, recordedEye, eyeSource, rawTrialId, trialSequence, globalTrialId, trialStartTime, nextStart, trialResult, trialEnd, phaseLabel, blockPhase, blockIndex, trialInBlock, fixOnset, stimulusOnset, responseMade, expectancyOnset, feedbackOnset, itiOnset, trialEndSource, trialDurationMs, trialDurationSec, nFix, nSacc, nBlink, blinkRate, meanPupil, medianPupil, stdPupil, minPupil, maxPupil, validPupilRatio, validGazeRatio, pupilZeroRatio, pupilExtremeRatio, qcMissingCoreMessages, qcInvalidTimeOrder, qcLowValidPupil, qcDuplicateRawTrialId, hasExplicitMetadata, ...
        'VariableNames', {'source_file', 'recorded_eye', 'eye_selection_source', 'trial_id', 'trial_sequence', 'global_trial_id', 'trial_start_time', 'next_trial_start_time', 'trial_result_time', 'trial_end_time', 'phase_label', 'block_phase', 'block_index', 'trial_in_block', 'fix_onset_time', 'stimulus_onset_time', 'response_made_time', 'expectancy_onset_time', 'feedback_onset_time', 'iti_onset_time', 'trial_end_source', 'trial_duration_ms', 'trial_duration_sec', 'n_fixations', 'n_saccades', 'n_blinks', 'blink_rate_per_min', 'mean_pupil_size', 'median_pupil_size', 'std_pupil_size', 'min_pupil_size', 'max_pupil_size', 'valid_pupil_ratio', 'valid_gaze_ratio', 'pupil_zero_ratio', 'pupil_extreme_ratio', 'qc_missing_core_messages', 'qc_invalid_time_order', 'qc_low_valid_pupil', 'qc_duplicate_raw_trial_id', 'has_explicit_block_metadata'});
    if any(version==3)
        trialTable.global_trial_id=rawTrialId;
    end
    trialTable.result_code=resultCode;
    trialTable.attempt_id=attemptId;
    trialTable.task_version=version;
    trialTable.outcome=outcome;
end

function blinkTable = blink_events_to_table(edf, sourceName, eyeData, trialTable)
    startTime = event_field(edf, 'Eblink', 'start');
    endTime = event_field(edf, 'Eblink', 'end');
    duration = event_field(edf, 'Eblink', 'duration');
    eye = event_text_field(edf, 'Eblink', 'eye', numel(startTime));
    n = numel(startTime);
    if n == 0
        blinkTable = empty_blink_table(); return;
    end
    sourceCol = repmat({sourceName}, n, 1); recordedEye = repmat({eyeData.recorded_eye}, n, 1);
    overlappingTrialId = nan(n, 1); overlappingBlockIndex = nan(n, 1); overlappingTrialInBlock = nan(n, 1); overlapType = repmat({'outside_trials'}, n, 1);
    for i = 1:n
        if isnan(endTime(i)); endTime(i) = startTime(i) + duration(i); end
        [trialIdx, type] = assign_event_to_trial(startTime(i), endTime(i), trialTable);
        overlapType{i} = type;
        if ~isnan(trialIdx)
            overlappingTrialId(i) = trialTable.global_trial_id(trialIdx);
            overlappingBlockIndex(i) = trialTable.block_index(trialIdx);
            overlappingTrialInBlock(i) = trialTable.trial_in_block(trialIdx);
        end
    end
    blinkTable = table(sourceCol, recordedEye, eye, startTime, endTime, duration, overlappingTrialId, overlappingBlockIndex, overlappingTrialInBlock, overlapType, ...
        'VariableNames', {'source_file', 'recorded_eye', 'event_eye', 'blink_start_time', 'blink_end_time', 'blink_duration_ms', 'overlapping_trial_id', 'overlapping_block_index', 'overlapping_trial_in_block', 'overlap_type'});
end

function eventTable = generic_event_table(edf, sourceName, eventName, recordedEye)
    startTime = event_field(edf, eventName, 'start');
    endTime = event_field(edf, eventName, 'end');
    duration = event_field(edf, eventName, 'duration');
    n = numel(startTime);
    if n == 0
        if strcmp(eventName, 'Efix'); eventTable = empty_fixation_table(); else; eventTable = empty_saccade_table(); end
        return;
    end
    sourceCol = repmat({sourceName}, n, 1); recordedEyeCol = repmat({recordedEye}, n, 1); eye = event_text_field(edf, eventName, 'eye', n);
    startX = first_existing_event_field(edf, eventName, {'start_x','gstx','startX'}, n); startY = first_existing_event_field(edf, eventName, {'start_y','gsty','startY'}, n);
    endX = first_existing_event_field(edf, eventName, {'end_x','genx','endX'}, n); endY = first_existing_event_field(edf, eventName, {'end_y','geny','endY'}, n);
    avgX = first_existing_event_field(edf, eventName, {'average_x','gavx','avgX'}, n); avgY = first_existing_event_field(edf, eventName, {'average_y','gavy','avgY'}, n);
    amplitude = first_existing_event_field(edf, eventName, {'amplitude','ampl'}, n); peakVelocity = first_existing_event_field(edf, eventName, {'peak_velocity','pvel'}, n);
    eventTable = table(sourceCol, recordedEyeCol, eye, startTime, endTime, duration, startX, startY, endX, endY, avgX, avgY, amplitude, peakVelocity, ...
        'VariableNames', {'source_file', 'recorded_eye', 'event_eye', 'start_time', 'end_time', 'duration_ms', 'start_x', 'start_y', 'end_x', 'end_y', 'average_x', 'average_y', 'amplitude', 'peak_velocity'});
end

function trialTable = add_trial_event_qc(trialTable, eyeData, segmentTable, blinkTable)
    n = height(trialTable);
    nTotalSamples = nan(n, 1); nValidPupilSamples = nan(n, 1); nValidGazeSamples = nan(n, 1); nTrueBlinkEvents = zeros(n, 1); trueBlinkDurationMs = zeros(n, 1); pupilLossEpisodeCount = zeros(n, 1); longestMissingSegmentMs = nan(n, 1);
    recordingGapOverlap = false(n, 1); qcTrialOutsideRecording = false(n, 1); qcTrialCrossesRecordingSegment = false(n, 1); qcUsesFallbackEnd = false(n, 1); qcMissingFeedbackOnset = false(n, 1); qcIncompleteFeedbackTrial = false(n, 1);
    t = eyeData.time; pupil = eyeData.pupil_raw; gx = eyeData.gaze_x; gy = eyeData.gaze_y;
    for i = 1:n
        ts = trialTable.trial_start_time(i); te = trialTable.trial_end_time(i);
        sampleMask = t >= ts & t <= te;
        nTotalSamples(i) = sum(sampleMask);
        validPupil = sampleMask & pupil > 0 & ~isnan(pupil);
        validGaze = sampleMask & ~isnan(gx) & ~isnan(gy);
        nValidPupilSamples(i) = sum(validPupil); nValidGazeSamples(i) = sum(validGaze);
        lossMask = sampleMask & (isnan(pupil) | pupil == 0);
        [pupilLossEpisodeCount(i), longestMissingSegmentMs(i)] = missing_episode_stats(t, lossMask);
        segMask = segmentTable.start_time <= te & segmentTable.end_time >= ts;
        if sum(segMask) == 0
            qcTrialOutsideRecording(i) = true;
        elseif sum(segMask) > 1
            qcTrialCrossesRecordingSegment(i) = true; recordingGapOverlap(i) = true;
        end
        qcUsesFallbackEnd(i) = ~strcmp(trialTable.trial_end_source{i}, 'TRIAL_RESULT');
        qcMissingFeedbackOnset(i) = strcmp(trialTable.block_phase{i}, 'feedback') && isnan(trialTable.feedback_onset_time(i));
        qcIncompleteFeedbackTrial(i) = strcmp(trialTable.block_phase{i}, 'feedback') && (trialTable.qc_missing_core_messages(i) || trialTable.qc_invalid_time_order(i) || qcMissingFeedbackOnset(i));
        if ~isempty(blinkTable)
            overlap = blinkTable.blink_start_time < te & blinkTable.blink_end_time > ts;
            nTrueBlinkEvents(i) = sum(overlap);
            if any(overlap)
                overlapDur = min(blinkTable.blink_end_time(overlap), te) - max(blinkTable.blink_start_time(overlap), ts);
                trueBlinkDurationMs(i) = sum(max(overlapDur, 0));
            end
        end
    end
    trialTable.n_total_samples = nTotalSamples;
    trialTable.n_valid_pupil_samples = nValidPupilSamples;
    trialTable.n_valid_gaze_samples = nValidGazeSamples;
    trialTable.valid_gaze_ratio = nValidGazeSamples ./ max(nTotalSamples, 1);
    trialTable.n_true_blink_events = nTrueBlinkEvents;
    trialTable.true_blink_duration_ms = trueBlinkDurationMs;
    trialTable.pupil_loss_episode_count = pupilLossEpisodeCount;
    trialTable.longest_missing_segment_ms = longestMissingSegmentMs;
    trialTable.recording_gap_overlap = recordingGapOverlap;
    trialTable.qc_trial_outside_recording = qcTrialOutsideRecording;
    trialTable.qc_trial_crosses_recording_segment = qcTrialCrossesRecordingSegment;
    trialTable.qc_uses_fallback_end = qcUsesFallbackEnd;
    trialTable.qc_missing_feedback_onset = qcMissingFeedbackOnset;
    trialTable.qc_incomplete_feedback_trial = qcIncompleteFeedbackTrial;
end

function [trialIdx, overlapType] = assign_event_to_trial(eventStart, eventEnd, trialTable)
    trialIdx = NaN; overlapType = 'outside_trials';
    if isempty(trialTable) || isnan(eventStart) || isnan(eventEnd)
        return;
    end
    overlaps = trialTable.trial_start_time < eventEnd & trialTable.trial_end_time > eventStart;
    idx = find(overlaps);
    if isempty(idx)
        return;
    end
    durations = zeros(numel(idx), 1);
    for j = 1:numel(idx)
        durations(j) = min(eventEnd, trialTable.trial_end_time(idx(j))) - max(eventStart, trialTable.trial_start_time(idx(j)));
    end
    [~, best] = max(durations);
    trialIdx = idx(best);
    if numel(idx) > 1
        overlapType = 'cross_trial_boundary';
    elseif eventStart >= trialTable.trial_start_time(trialIdx) && eventEnd <= trialTable.trial_end_time(trialIdx)
        overlapType = 'within_trial';
    else
        overlapType = 'partial_trial_overlap';
    end
end

function [count, longestMs] = missing_episode_stats(t, mask)
    count = 0; longestMs = 0;
    idx = find(mask);
    if isempty(idx); return; end
    breaks = [1; find(diff(idx) > 1) + 1; numel(idx) + 1];
    count = numel(breaks) - 1;
    for i = 1:count
        runIdx = idx(breaks(i):breaks(i + 1) - 1);
        if numel(runIdx) > 1
            longestMs = max(longestMs, t(runIdx(end)) - t(runIdx(1)));
        end
    end
end

function summary = summarize_file(edf, fileInfo, sourceEdf, stagedEdf, msgTable, trialTable, pupilTable, blinkTable, segmentTable, eyeData, conversionStatus, conversionError, converterVersion)
    summary = blank_file_summary();
    summary.source_file = fileInfo.name; summary.source_edf = sourceEdf; summary.staged_edf = stagedEdf; summary.conversion_status = conversionStatus; summary.conversion_error_message = conversionError; summary.converter_version = converterVersion; summary.source_edf_size = fileInfo.bytes; summary.source_edf_modified_time = fileInfo.date;
    if isempty(edf) || ~strcmp(conversionStatus, 'success'); return; end
    sampleTime = eyeData.time; pupilRaw = eyeData.pupil_raw; pupilClean = eyeData.pupil_zero_cleaned; validPupil = pupilClean(~isnan(pupilClean));
    dt = diff(sampleTime); positiveDt = dt(dt > 0); medianDt = safe_median(positiveDt);
    firstTime = safe_first(sampleTime); lastTime = safe_last(sampleTime); wallSpanSec = (lastTime - firstTime) / 1000;
    actualDurationSec = safe_sum(segmentTable.duration_ms) / 1000;
    validGaze = ~isnan(eyeData.gaze_x) & ~isnan(eyeData.gaze_y);
    summary.n_samples = numel(sampleTime); summary.n_messages = height(msgTable); summary.n_trials = height(trialTable); summary.recording_duration_ms = actualDurationSec * 1000; summary.recording_duration_sec = actualDurationSec;
    summary.n_fixations = numel(event_field(edf, 'Efix', 'start')); summary.n_saccades = numel(event_field(edf, 'Esacc', 'start')); summary.n_blinks = height(blinkTable); summary.blink_event_count = height(blinkTable); summary.blink_rate_per_min = safe_rate(height(blinkTable), actualDurationSec, 60);
    summary.mean_fix_duration_ms = safe_mean(event_field(edf, 'Efix', 'duration')); summary.mean_sacc_duration_ms = safe_mean(event_field(edf, 'Esacc', 'duration')); summary.mean_blink_duration_ms = safe_mean(blinkTable.blink_duration_ms);
    summary.valid_pupil_samples = numel(validPupil); summary.valid_pupil_ratio = safe_ratio(numel(validPupil), numel(pupilRaw)); summary.pupil_zero_samples = sum(pupilRaw == 0); summary.pupil_zero_ratio = safe_ratio(sum(pupilRaw == 0), numel(pupilRaw)); summary.pupil_extreme_samples = sum(pupilRaw > 5000); summary.pupil_extreme_ratio = safe_ratio(sum(pupilRaw > 5000), numel(pupilRaw));
    summary.mean_pupil_size = safe_mean(validPupil); summary.median_pupil_size = safe_median(validPupil); summary.std_pupil_size = safe_std(validPupil); summary.min_pupil_size = safe_min(validPupil); summary.max_pupil_size = safe_max(validPupil); summary.sample_rate_hz = 1000 / medianDt; summary.first_time = firstTime; summary.last_time = lastTime;
    summary.recorded_eye = eyeData.recorded_eye; summary.eye_selection_source = eyeData.eye_selection_source; summary.binocular_available = eyeData.binocular_available; summary.left_valid_ratio = eyeData.left_valid_ratio; summary.right_valid_ratio = eyeData.right_valid_ratio; summary.median_sample_interval_ms = medianDt;
    summary.duplicate_timestamp_count = sum(dt == 0); summary.nonpositive_dt_count = sum(dt <= 0); summary.large_gap_count = max(height(segmentTable) - 1, 0); summary.recording_segment_count = height(segmentTable); summary.actual_recording_duration_sec = actualDurationSec; summary.wall_clock_span_sec = wallSpanSec;
    summary.valid_gaze_ratio = safe_ratio(sum(validGaze), numel(validGaze)); summary.missing_gaze_ratio = safe_ratio(sum(~validGaze), numel(validGaze)); summary.pupil_loss_episode_count = count_missing_episodes(pupilRaw == 0 | isnan(pupilRaw));
    summary.calibration_record_count = count_message_pattern(msgTable, 'CAL|CALIBRATION'); summary.validation_record_count = count_message_pattern(msgTable, 'VALID|VALIDATION'); summary.drift_correction_count = count_message_pattern(msgTable, 'DRIFT');
    if ~isempty(trialTable)
        blockValues = trialTable.block_index(~isnan(trialTable.block_index)); summary.n_blocks_detected = numel(unique(blockValues)); summary.n_duplicate_raw_trial_id = sum(trialTable.qc_duplicate_raw_trial_id); summary.n_missing_trial_result = sum(isnan(trialTable.trial_result_time)); summary.n_trials_using_fallback_end = sum(~strcmp(trialTable.trial_end_source, 'TRIAL_RESULT')); summary.has_explicit_block_metadata = any(trialTable.has_explicit_block_metadata);
    end
end

function summary = blank_file_summary()
    summary = struct('source_file', '', 'source_edf', '', 'staged_edf', '', 'n_samples', NaN, 'n_messages', NaN, 'n_trials', NaN, 'recording_duration_ms', NaN, 'recording_duration_sec', NaN, 'n_fixations', NaN, 'n_saccades', NaN, 'n_blinks', NaN, 'blink_rate_per_min', NaN, 'mean_fix_duration_ms', NaN, 'mean_sacc_duration_ms', NaN, 'mean_blink_duration_ms', NaN, 'valid_pupil_samples', NaN, 'valid_pupil_ratio', NaN, 'pupil_zero_samples', NaN, 'pupil_zero_ratio', NaN, 'pupil_extreme_samples', NaN, 'pupil_extreme_ratio', NaN, 'mean_pupil_size', NaN, 'median_pupil_size', NaN, 'std_pupil_size', NaN, 'min_pupil_size', NaN, 'max_pupil_size', NaN, 'sample_rate_hz', NaN, 'first_time', NaN, 'last_time', NaN, 'n_blocks_detected', NaN, 'n_duplicate_raw_trial_id', NaN, 'n_missing_trial_result', NaN, 'n_trials_using_fallback_end', NaN, 'has_explicit_block_metadata', false, 'conversion_status', '', 'conversion_error_message', '', 'recorded_eye', '', 'eye_selection_source', '', 'binocular_available', false, 'left_valid_ratio', NaN, 'right_valid_ratio', NaN, 'median_sample_interval_ms', NaN, 'duplicate_timestamp_count', NaN, 'nonpositive_dt_count', NaN, 'large_gap_count', NaN, 'recording_segment_count', NaN, 'actual_recording_duration_sec', NaN, 'wall_clock_span_sec', NaN, 'valid_gaze_ratio', NaN, 'missing_gaze_ratio', NaN, 'blink_event_count', NaN, 'pupil_loss_episode_count', NaN, 'calibration_record_count', NaN, 'validation_record_count', NaN, 'drift_correction_count', NaN, 'converter_version', '', 'source_edf_size', NaN, 'source_edf_modified_time', '');
end

function [blockIndex, trialInBlock] = infer_blocks_from_phase(phaseLabel)
    n = numel(phaseLabel); blockIndex = nan(n, 1); trialInBlock = nan(n, 1); currentBlock = 0; currentTrial = 0; prevPhase = '';
    for i = 1:n
        phase = phaseLabel{i};
        if isempty(prevPhase) || ~strcmp(phase, prevPhase); currentBlock = currentBlock + 1; currentTrial = 1; else; currentTrial = currentTrial + 1; end
        blockIndex(i) = currentBlock; trialInBlock(i) = currentTrial; prevPhase = phase;
    end
end

function tf = has_missing_core_messages(blockPhase, fixOnset, stimulusOnset, responseMade, expectancyOnset, feedbackOnset, itiOnset, trialResult)
    coreMissing = isnan(fixOnset) || isnan(stimulusOnset) || isnan(responseMade) || isnan(itiOnset) || isnan(trialResult);
    if strcmp(blockPhase, 'feedback'); tf = coreMissing || isnan(expectancyOnset) || isnan(feedbackOnset); else; tf = coreMissing; end
end

function tf = has_invalid_time_order(blockPhase, startTime, fixOnset, stimulusOnset, responseMade, expectancyOnset, feedbackOnset, itiOnset)
    tf = false; ordered = [startTime, fixOnset, stimulusOnset, responseMade];
    if any(isnan(ordered)) || any(diff(ordered) < 0); tf = true; return; end
    if strcmp(blockPhase, 'feedback'); ordered = [responseMade, expectancyOnset, feedbackOnset, itiOnset]; if any(isnan(ordered)) || any(diff(ordered) < 0); tf = true; end; end
end

function value = first_token_as_number(messages, pattern)
    value = NaN; for i = 1:numel(messages); token = regexp(messages{i}, pattern, 'tokens', 'once'); if ~isempty(token); value = str2double(token{1}); return; end; end
end
function value = first_token_as_text(messages, pattern)
    value = ''; for i = 1:numel(messages); token = regexp(messages{i}, pattern, 'tokens', 'once'); if ~isempty(token); value = token{1}; return; end; end
end
function label = infer_phase_from_chunk(chunk)
    label = 'unknown'; if any(~cellfun('isempty', regexp(chunk.message, '^NORES_TRIAL_\d+_', 'once'))); label = 'no_feedback'; return; end; if any(~cellfun('isempty', regexp(chunk.message, '^RES_TRIAL_\d+_', 'once'))); label = 'feedback'; end
end
function label = normalize_block_phase(token)
    token = upper(strtrim(token)); switch token; case {'NORES', 'NO_FEEDBACK'}; label = 'no_feedback'; case {'RES', 'FEEDBACK'}; label = 'feedback'; otherwise; label = 'unknown'; end
end
function value = first_time_for_pattern(chunk, pattern)
    value = NaN; for i = 1:height(chunk); if ~isempty(regexpi(chunk.message{i}, pattern, 'once')); value = chunk.time(i); return; end; end
end
function value = last_time_for_pattern(chunk, pattern)
    value = NaN; for i = 1:height(chunk); if ~isempty(regexpi(chunk.message{i}, pattern, 'once')); value = chunk.time(i); end; end
end
function counts = count_duplicates(values)
    counts = zeros(size(values)); if isempty(values); return; end; uniqueValues = unique(values); for i = 1:numel(uniqueValues); mask = values == uniqueValues(i); counts(mask) = sum(mask); end
end
function n = count_message_pattern(msgTable, pattern)
    n = 0; if isempty(msgTable); return; end; for i = 1:height(msgTable); if ~isempty(regexpi(msgTable.message{i}, pattern, 'once')); n = n + 1; end; end
end
function n = count_missing_episodes(mask)
    idx = find(mask); if isempty(idx); n = 0; else; n = 1 + sum(diff(idx) > 1); end
end

function msgTable = messages_to_table(msg)
    if isempty(msg) || ~has_member(msg, 'time') || ~has_member(msg, 'info')
        msgTable = empty_message_table(); return;
    end
    info = msg.info;
    if ischar(info); info = cellstr(info); end
    msgTable = table(make_column(msg.time), reshape(info(:), [], 1), 'VariableNames', {'time', 'message'});
end

function tbl = empty_message_table()
    tbl = table(zeros(0, 1), cell(0, 1), 'VariableNames', {'time', 'message'});
end
function tbl = empty_pupil_table()
    tbl = table(cell(0,1), zeros(0,1), cell(0,1), cell(0,1), false(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), cell(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), false(0,1), false(0,1), false(0,1), false(0,1), zeros(0,1), zeros(0,1), cell(0,1), 'VariableNames', {'source_file','time','recorded_eye','eye_selection_source','binocular_available','left_valid_ratio','right_valid_ratio','pupil_size_raw','pupil_size_zero_cleaned','pupil_size_clean','cleaning_level','gaze_x','gaze_y','left_pupil_size_raw','right_pupil_size_raw','left_gaze_x','right_gaze_x','left_gaze_y','right_gaze_y','is_zero_artifact','is_extreme_artifact','is_missing_pupil','is_missing_gaze','sample_status','tracking_status','available_status_fields'});
end
function tbl = empty_trial_table()
    tbl = table();
end
function tbl = empty_blink_table()
    tbl = table(cell(0,1), cell(0,1), cell(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), cell(0,1), 'VariableNames', {'source_file','recorded_eye','event_eye','blink_start_time','blink_end_time','blink_duration_ms','overlapping_trial_id','overlapping_block_index','overlapping_trial_in_block','overlap_type'});
end
function tbl = empty_fixation_table()
    tbl = empty_generic_event_table();
end
function tbl = empty_saccade_table()
    tbl = empty_generic_event_table();
end
function tbl = empty_generic_event_table()
    tbl = table(cell(0,1), cell(0,1), cell(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), 'VariableNames', {'source_file','recorded_eye','event_eye','start_time','end_time','duration_ms','start_x','start_y','end_x','end_y','average_x','average_y','amplitude','peak_velocity'});
end
function tbl = empty_segment_table()
    tbl = table(zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), zeros(0,1), 'VariableNames', {'segment_id','start_time','end_time','n_samples','duration_ms','median_dt_ms','largest_gap_ms'});
end
function eyeData = empty_eye_data()
    eyeData = struct('time', [], 'pupil_raw', [], 'gaze_x', [], 'gaze_y', [], 'pupil_zero_cleaned', [], 'recorded_eye', '', 'eye_selection_source', '', 'binocular_available', false, 'left_valid_ratio', NaN, 'right_valid_ratio', NaN, 'left_pupil', [], 'right_pupil', [], 'left_gaze_x', [], 'right_gaze_x', [], 'left_gaze_y', [], 'right_gaze_y', [], 'sample_status', [], 'tracking_status', [], 'available_status_fields', '');
end

function x = clean_pupil(x)
    x = make_column(x); if isempty(x); return; end; x(x == 0) = NaN;
end
function x = make_column(x)
    if isempty(x); x = []; else; x = double(x(:)); end
end
function value = safe_mean(x)
    x = make_column(x); x = x(~isnan(x)); if isempty(x); value = NaN; else; value = mean(x); end
end
function value = safe_median(x)
    x = make_column(x); x = x(~isnan(x)); if isempty(x); value = NaN; else; value = median(x); end
end
function value = safe_std(x)
    x = make_column(x); x = x(~isnan(x)); if numel(x) <= 1; value = NaN; else; value = std(x); end
end
function value = safe_min(x)
    x = make_column(x); x = x(~isnan(x)); if isempty(x); value = NaN; else; value = min(x); end
end
function value = safe_max(x)
    x = make_column(x); x = x(~isnan(x)); if isempty(x); value = NaN; else; value = max(x); end
end
function value = safe_sum(x)
    x = make_column(x); x = x(~isnan(x)); if isempty(x); value = 0; else; value = sum(x); end
end
function value = safe_ratio(numerator, denominator)
    if isempty(denominator) || denominator == 0 || isnan(denominator); value = NaN; else; value = numerator / denominator; end
end
function value = safe_rate(count, durationSec, scale)
    if isempty(durationSec) || durationSec <= 0 || isnan(durationSec); value = NaN; else; value = (count / durationSec) * scale; end
end
function value = safe_first(x)
    x = make_column(x); if isempty(x); value = NaN; else; value = x(1); end
end
function value = safe_last(x)
    x = make_column(x); if isempty(x); value = NaN; else; value = x(end); end
end

function tf = has_member(s, name)
    tf = false;
    if isstruct(s); tf = isfield(s, name); elseif isobject(s); tf = isprop(s, name); end
end
function value = get_sample_field(edf, name)
    if has_member(edf.Samples, name); value = edf.Samples.(name); else; value = []; end
end
function value = event_field(edf, eventName, fieldName)
    value = [];
    if has_member(edf, 'Events') && has_member(edf.Events, eventName) && has_member(edf.Events.(eventName), fieldName)
        value = make_column(edf.Events.(eventName).(fieldName));
    end
end
function value = event_text_field(edf, eventName, fieldName, n)
    value = repmat({''}, n, 1);
    if has_member(edf, 'Events') && has_member(edf.Events, eventName) && has_member(edf.Events.(eventName), fieldName)
        raw = edf.Events.(eventName).(fieldName);
        if isnumeric(raw)
            raw = arrayfun(@num2str, raw(:), 'UniformOutput', false);
        elseif ischar(raw)
            raw = cellstr(raw);
        end
        raw = reshape(raw(:), [], 1);
        value(1:min(n, numel(raw))) = raw(1:min(n, numel(raw)));
    end
end
function value = first_existing_event_field(edf, eventName, names, n)
    value = nan(n, 1);
    for i = 1:numel(names)
        x = event_field(edf, eventName, names{i});
        if ~isempty(x)
            value(1:min(n, numel(x))) = x(1:min(n, numel(x))); return;
        end
    end
end
function x = optional_sample_vector(edf, names, n)
    x = nan(n, 1);
    for i = 1:numel(names)
        if has_member(edf.Samples, names{i})
            raw = edf.Samples.(names{i});
            if isnumeric(raw) && numel(raw) == n
                x = make_column(raw); return;
            end
        end
    end
end
function text = available_sample_status_fields(edf)
    names = {};
    candidates = {'status','flags','input','headTarget'};
    for i = 1:numel(candidates)
        if has_member(edf.Samples, candidates{i}); names{end + 1} = candidates{i}; end %#ok<AGROW>
    end
    text = strjoin(names, ';');
end
function write_table_utf8(tbl, path)
    try
        writetable(tbl, path, 'Encoding', 'UTF-8');
    catch
        writetable(tbl, path);
    end
end

function tbl = vertcat_nonempty(parts)
    keep = false(numel(parts), 1);
    for i = 1:numel(parts); keep(i) = ~isempty(parts{i}) && width(parts{i}) > 0; end
    if any(keep); tbl = vertcat(parts{keep}); else; tbl = table(); end
end

