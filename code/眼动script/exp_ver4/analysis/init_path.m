function init_path()
% 初始化分析工具路径
% 将 @Edf2Mat 类文件夹及其 private/ 子目录加入 MATLAB 路径

    rootDir = fileparts(mfilename('fullpath'));

    classDir = fullfile(rootDir, '@Edf2Mat');
    privateDir = fullfile(classDir, 'private');
    utilsDir = fullfile(rootDir, 'utils');

    addpath(rootDir);
    addpath(classDir);
    addpath(privateDir);
    addpath(utilsDir);

    fprintf('分析路径已初始化:\n');
    fprintf('  %s\n', rootDir);
    fprintf('  %s\n', classDir);
    fprintf('  %s\n', privateDir);
end
