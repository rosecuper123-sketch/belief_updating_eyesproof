function test_top_clip
% 诊断文字上端截断问题
% 在屏幕顶部画参考线 + 测试字，Save screenshot
clear; clc; sca;

outDir = fullfile(pwd, 'test_top_clip');
if ~exist(outDir, 'dir'), mkdir(outDir); end

try
    Screen('Preference', 'SkipSyncTests', 1);
    Screen('Preference', 'TextEncodingLocale', 'UTF-8');
    [window, Rect] = PsychImaging('OpenWindow', 0, [128 128 128]);
    KbName('UnifyKeyNames');
    
    [sw, sh] = Screen('WindowSize', window);
    fprintf('Resolution: %d x %d\n', sw, sh);
    
    % 测试字体
    fontNames = {'Simsun', 'SimHei', 'Microsoft YaHei', 'Arial'};
    available = cell(0);
    for i = 1:length(fontNames)
        try
            Screen('TextFont', window, fontNames{i});
            available{end+1} = fontNames{i};
        catch
        end
    end
    fprintf('Available fonts: %s\n', strjoin(available, ', '));
    
    testSizes = [25 35 45 55 65];
    testText = '你选择的抽奖机:';
    lineY = 20:20:200;  % 参考线位置
    
    % --- 截图1: 参考线 + 不同字号测试 ---
    Screen('FillRect', window, [128 128 128]);
    
    % 屏幕顶部红色边界线
    Screen('DrawLine', window, [255 0 0], 0, 0, sw, 0, 3);
    Screen('DrawLine', window, [255 0 0], 0, 1, sw, 1, 1);
    
    % 参考横线
    for i = 1:length(lineY)
        y = lineY(i);
        Screen('DrawLine', window, [0 0 0], 0, y, sw, y, 1);
        DrawFormattedText(window, num2str(y), 5, y-10, [255 0 0]);
    end
    
    % 不同字号从左到右排列
    Screen('TextFont', window, available{1});
    for i = 1:length(testSizes)
        sz = testSizes(i);
        Screen('TextSize', window, sz);
        x = 40;
        y = 70 + (i-1) * 80;
        DrawFormattedText(window, [num2str(sz) 'pt: ' testText], x, y, [0 0 0]);
        % 画文字定位标记
        Screen('DrawLine', window, [0 0 255], x, y, x+20, y, 2);
    end
    
    % 底部：用 Screen('DrawText') 测试
    Screen('TextSize', window, 35);
    yBase = 500;
    Screen('DrawLine', window, [0 100 0], 0, yBase+35, sw, yBase+35, 1);
    DrawFormattedText(window, 'DrawFormattedText y=500', 40, 460, [0 0 0]);
    DrawFormattedText(window, [testText ' (DrawFormattedText)'], 40, yBase, [0 0 0]);
    Screen('DrawText', window, double([testText ' (DrawText baseline)']), 40, yBase+35+40, [0 0 0]);
    
    Screen('Flip', window);
    WaitSecs(0.5);
    imwrite(Screen('GetImage', window), fullfile(outDir, '01_font_ascender_test.png'));
    fprintf('Saved: 01_font_ascender_test.png\n');
    
    % --- 截图2: label_y 实际绘制测试 ---
    Screen('FillRect', window, [128 128 128]);
    Screen('DrawLine', window, [255 0 0], 0, 0, sw, 0, 3);
    
    Screen('TextSize', window, 45);
    for yTest = [50 60 70 80 90 100]
        Screen('DrawLine', window, [0 0 0], 0, yTest, sw, yTest, 1);
        DrawFormattedText(window, ['y=' num2str(yTest)], 10, yTest, [0 0 0]);
    end
    
    % 模拟实际 label 位置
    Screen('TextSize', window, 35);
    label_y = 70;
    DrawFormattedText(window, double('你选择的抽奖机:'), Rect(3)*0.02, label_y, [0 0 0]);
    Screen('DrawLine', window, [0 0 255], Rect(3)*0.02, label_y, Rect(3)*0.02+30, label_y, 2);
    
    % 机器图标模拟框
    trial_wid = 150; trial_hei = 179;
    Screen('FrameRect', window, [0 0 0], [Rect(3)*0.02, label_y+46, Rect(3)*0.02+trial_wid, label_y+46+trial_hei], 2);
    
    Screen('Flip', window);
    WaitSecs(0.5);
    imwrite(Screen('GetImage', window), fullfile(outDir, '02_label_position.png'));
    fprintf('Saved: 02_label_position.png\n');
    
    % --- 截图3: 像素自检—顶部4行 ---
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, 45);
    Screen('TextFont', window, available{1});
    
    % 顶部画测试文字，y=0, 30, 60, 90
    for yPos = [10 40 70 100]
        Screen('DrawLine', window, [0 0 255], 0, yPos, sw, yPos, 1);
        DrawFormattedText(window, double('测试文字ABCD'), 100, yPos, [0 0 0]);
    end
    
    Screen('Flip', window);
    WaitSecs(0.5);
    img = Screen('GetImage', window);
    imwrite(img, fullfile(outDir, '03_pixel_check.png'));
    
    % 像素自检
    for y = 1:5:50
        px = squeeze(img(y, 100, :))';
        fprintf('  y=%3d px=[%3d %3d %3d]\n', y, px(1), px(2), px(3));
    end
    
    sca;
    ShowCursor;
    fprintf('=== DONE ===\n');
    
catch ME
    sca;
    ShowCursor;
    fprintf('ERROR: %s\n', ME.message);
    rethrow(ME);
end
end
