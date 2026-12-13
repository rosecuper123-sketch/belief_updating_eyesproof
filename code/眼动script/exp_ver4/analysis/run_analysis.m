function results = run_analysis(edfDir)
% 主分析流水线: 从 EDF 到完整眼动报告
%
%   results = run_analysis(edfDir)
%
% 输入:
%   edfDir - EDF 文件所在目录 (默认 '../实验程序目录/eyedata')
%
% 工作流:
%   1. 初始化路径
%   2. 批量 EDF → MAT 转换
%   3. 逐被试: 提取试次 → 分析注视/瞳孔/眨眼 → 汇总

    if nargin < 1 || isempty(edfDir)
        rootDir = fileparts(mfilename('fullpath'));
        edfDir = fullfile(rootDir, 'eyedata');
    end

    rootDir = fileparts(mfilename('fullpath'));
    matDir = fullfile(rootDir, 'converted');
    resultDir = fullfile(rootDir, 'results');

    if ~exist(resultDir, 'dir'), mkdir(resultDir); end
    if ~exist(matDir, 'dir'), mkdir(matDir); end

    % Step 1: 路径初始化
    init_path();

    % Step 2: 批量转换
    if ~exist(edfDir, 'dir')
        warning('EDF目录不存在: %s\n请指定正确的目录路径', edfDir);
        results = [];
        return;
    end
    convResults = batch_convert(edfDir, matDir);

    % 筛选成功转换的文件
    okFiles = convResults(strcmp({convResults.status}, 'OK'));
    nSubj = numel(okFiles);
    if nSubj == 0
        error('没有成功转换的 EDF 文件');
    end
    fprintf('\n===== 开始处理 %d 名被试 =====\n\n', nSubj);

    % Step 3: 逐被试分析
    allGaze = cell(nSubj, 1);
    allPupil = cell(nSubj, 1);
    allBlink = cell(nSubj, 1);
    allTrials = cell(nSubj, 1);

    for s = 1:nSubj
        subject = okFiles(s).subject;
        fprintf('[%d/%d] %s\n', s, nSubj, subject);

        data = load(okFiles(s).matPath, 'edf');
        edf = data.edf;

        % 3a. 试次提取
        trials = extract_trials(edf);
        allTrials{s} = trials;

        % 3b. 注视轨迹分析
        gaze = analyze_gaze(edf, trials);
        allGaze{s} = gaze;

        % 3c. 瞳孔分析
        pupil = analyze_pupil(edf, trials);
        allPupil{s} = pupil;

        % 3d. 眨眼分析
        blink = analyze_blink(edf, trials);
        allBlink{s} = blink;

        % 3e. 单被试图表
        plot_tools(edf, trials, pupil, gaze, blink, ...
            fullfile(resultDir, subject));

        % 3f. 保存单被试结果
        subjResult = struct('subject', subject, 'trials', trials, ...
            'gaze', gaze, 'pupil', pupil, 'blink', blink);
        save(fullfile(resultDir, [subject '_results.mat']), '-struct', 'subjResult');
    end

    % Step 4: 跨被试汇总
    fprintf('\n===== 汇总完毕, 结果保存至 %s =====\n', resultDir);

    results = struct();
    results.conversion = convResults;
    results.subjects = {okFiles.subject};
    results.all_trials = allTrials;
    results.all_gaze = allGaze;
    results.all_pupil = allPupil;
    results.all_blink = allBlink;

    save(fullfile(resultDir, '_all_results.mat'), '-struct', 'results');
    fprintf('分析完成.\n');
end
