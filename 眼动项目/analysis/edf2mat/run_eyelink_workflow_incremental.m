function results = run_eyelink_workflow_incremental(dataDir, edfmexDir, outputDir, forceReprocess)
%RUN_EYELINK_WORKFLOW_INCREMENTAL Convert only EDF files that need conversion.
% The complete converter remains run_eyelink_workflow_v5. This wrapper only
% decides which EDFs are stale based on source metadata and converter version.

    converterVersion = 'run_eyelink_workflow_v5_eye_events_segments_v3';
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
    if nargin < 4 || isempty(forceReprocess)
        forceReprocess = false;
    end
    assert(exist(dataDir, 'dir') == 7, 'Data directory not found: %s', dataDir);
    assert(exist(edfmexDir, 'dir') == 7, 'edfmex directory not found: %s', edfmexDir);
    if exist(outputDir, 'dir') ~= 7
        mkdir(outputDir);
    end

    edfFiles = dir(fullfile(dataDir, '*.edf'));
    assert(~isempty(edfFiles), 'No EDF files found in: %s', dataDir);
    pendingFiles = {};
    skippedFiles = {};
    for iFile = 1:numel(edfFiles)
        srcFile = fullfile(dataDir, edfFiles(iFile).name);
        [~, baseName] = fileparts(srcFile);
        [ok, reason] = has_current_successful_exports(outputDir, baseName, edfFiles(iFile), converterVersion);
        if forceReprocess || ~ok
            pendingFiles{end + 1} = srcFile; %#ok<AGROW>
            fprintf('[pending] %s: %s\n', edfFiles(iFile).name, reason);
        else
            skippedFiles{end + 1} = edfFiles(iFile).name; %#ok<AGROW>
            fprintf('[skip] %s: current successful exports found\n', edfFiles(iFile).name);
        end
    end

    fprintf('Found %d EDF file(s). Pending: %d. Skipped current: %d.\n', numel(edfFiles), numel(pendingFiles), numel(skippedFiles));
    if isempty(pendingFiles)
        results = rebuild_combined_summaries(outputDir);
        return;
    end

    tempDataDir = fullfile(tempdir, ['eyelink_incremental_data_' datestr(now, 'yyyymmdd_HHMMSSFFF')]);
    mkdir(tempDataDir);
    cleanupObj = onCleanup(@() cleanup_temp_dir(tempDataDir)); %#ok<NASGU>
    for iFile = 1:numel(pendingFiles)
        [~, name, ext] = fileparts(pendingFiles{iFile});
        copyfile(pendingFiles{iFile}, fullfile(tempDataDir, [name ext]), 'f');
    end
    results = run_eyelink_workflow_v5(tempDataDir, edfmexDir, outputDir);
    results = rebuild_combined_summaries(outputDir);
end

function [tf, reason] = has_current_successful_exports(outputDir, subject, edfInfo, converterVersion)
    subjectDir = fullfile(outputDir, subject);
    required = {fullfile(subjectDir, [subject '_trial_summary.csv']), fullfile(subjectDir, [subject '_pupil_samples.csv']), fullfile(subjectDir, [subject '_file_summary.csv']), fullfile(subjectDir, [subject '_blink_events.csv']), fullfile(subjectDir, [subject '_recording_segments.csv'])};
    for i = 1:numel(required)
        if exist(required{i}, 'file') ~= 2 || dir(required{i}).bytes == 0
            tf = false; reason = ['missing_or_empty_output: ' required{i}]; return;
        end
    end
    try
        fileTable = readtable(required{3}, 'TextType', 'string');
        trialTable = readtable(required{1});
        if ~ismember('conversion_status', fileTable.Properties.VariableNames) || ~any(strcmpi(string(fileTable.conversion_status), "success"))
            tf = false; reason = 'conversion_status_not_success'; return;
        end
        if ismember('converter_version', fileTable.Properties.VariableNames) && ~any(strcmp(string(fileTable.converter_version), string(converterVersion)))
            tf = false; reason = 'converter_version_changed'; return;
        end
        if ismember('source_edf_size', fileTable.Properties.VariableNames) && ~any(fileTable.source_edf_size == edfInfo.bytes)
            tf = false; reason = 'source_edf_size_changed'; return;
        end
        if isempty(trialTable) || height(trialTable) == 0
            tf = false; reason = 'empty_trial_summary'; return;
        end
        tf = true; reason = 'current';
    catch ME
        tf = false; reason = ['summary_read_failed: ' ME.message];
    end
end

function results = rebuild_combined_summaries(outputDir)
    subjectDirs = dir(outputDir);
    fileTables = {}; trialTables = {};
    for iDir = 1:numel(subjectDirs)
        if ~subjectDirs(iDir).isdir || startsWith(subjectDirs(iDir).name, '.')
            continue;
        end
        subject = subjectDirs(iDir).name;
        subjectDir = fullfile(outputDir, subject);
        fileCsv = fullfile(subjectDir, [subject '_file_summary.csv']);
        trialCsv = fullfile(subjectDir, [subject '_trial_summary.csv']);
        if exist(fileCsv, 'file') == 2 && dir(fileCsv).bytes > 0
            fileTables{end + 1} = readtable(fileCsv); %#ok<AGROW>
        end
        if exist(trialCsv, 'file') == 2 && dir(trialCsv).bytes > 0
            trialTables{end + 1} = readtable(trialCsv); %#ok<AGROW>
        end
    end
    results = struct();
    if isempty(fileTables); results.fileSummary = table(); else; results.fileSummary = vertcat(fileTables{:}); write_table_utf8(results.fileSummary, fullfile(outputDir, 'all_files_summary.csv')); end
    if isempty(trialTables); results.trialSummary = table(); else; results.trialSummary = vertcat(trialTables{:}); write_table_utf8(results.trialSummary, fullfile(outputDir, 'all_trials_summary.csv')); end
    save(fullfile(outputDir, 'eyelink_workflow_results.mat'), 'results');
    fprintf('Combined summaries rebuilt in %s\n', outputDir);
end

function cleanup_temp_dir(tempDataDir)
    if exist(tempDataDir, 'dir') == 7
        try
            rmdir(tempDataDir, 's');
        catch ME
            warning('run_eyelink_workflow_incremental:CleanupFailed', 'Could not remove temp directory %s: %s', tempDataDir, ME.message);
        end
    end
end

function write_table_utf8(tbl, path)
    try
        writetable(tbl, path, 'Encoding', 'UTF-8');
    catch
        writetable(tbl, path);
    end
end
