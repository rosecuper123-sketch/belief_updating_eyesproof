function results = batch_convert(edfDir, matDir)
% 批量将 EDF 文件转换为 MAT 文件
%
%   results = batch_convert(edfDir, matDir)
%
% 输入:
%   edfDir  - 包含 .edf 文件的目录路径 (字符串, 默认 'eyedata')
%   matDir  - MAT 文件输出目录 (字符串, 默认 'converted')
%
% 输出:
%   results - 结构体数组, 每项含 subject, status, edfPath, matPath, message

    if nargin < 1 || isempty(edfDir)
        edfDir = fullfile(fileparts(mfilename('fullpath')), 'eyedata');
    end
    if nargin < 2 || isempty(matDir)
        matDir = fullfile(fileparts(mfilename('fullpath')), 'converted');
    end

    if ~exist(matDir, 'dir')
        mkdir(matDir);
    end

    edfFiles = dir(fullfile(edfDir, '*.edf'));
    nFiles = numel(edfFiles);
    results = struct('subject', {}, 'status', {}, 'edfPath', {}, 'matPath', {}, 'message', {});

    if nFiles == 0
        fprintf('警告: 在 %s 中未找到 .edf 文件\n', edfDir);
        return;
    end

    fprintf('找到 %d 个 EDF 文件, 开始转换...\n', nFiles);

    for i = 1:nFiles
        edfPath = fullfile(edfDir, edfFiles(i).name);
        [~, name, ~] = fileparts(edfFiles(i).name);
        matPath = fullfile(matDir, [name '.mat']);

        result.subject = name;
        result.edfPath = edfPath;
        result.matPath = matPath;

        fprintf('[%d/%d] %s ... ', i, nFiles, name);

        try
            edf = Edf2Mat(edfPath);
            edf.save();  % 保存到默认 .mat 路径

            % 移动到目标目录
            defaultMat = strrep(edfPath, '.edf', '.mat');
            if ~strcmp(defaultMat, matPath)
                movefile(defaultMat, matPath, 'f');
            end

            result.status = 'OK';
            result.message = sprintf('样本数: %d, 事件数: %d', ...
                numel(edf.Samples.time), numel(edf.Events.Messages.time));
            fprintf('OK (%s)\n', result.message);
        catch ME
            result.status = 'FAIL';
            result.message = ME.message;
            fprintf('FAIL (%s)\n', ME.message);
        end

        results(i) = result;
    end

    % 汇总报告
    nOK = sum(strcmp({results.status}, 'OK'));
    nFail = nFiles - nOK;
    fprintf('\n转换完毕: %d 成功, %d 失败\n', nOK, nFail);

    if nFail > 0
        fprintf('失败文件:\n');
        failIdx = find(strcmp({results.status}, 'FAIL'));
        for j = 1:numel(failIdx)
            fprintf('  %s: %s\n', results(failIdx(j)).subject, results(failIdx(j)).message);
        end
    end

    % 保存转换报告
    save(fullfile(matDir, '_batch_report.mat'), 'results');
end
