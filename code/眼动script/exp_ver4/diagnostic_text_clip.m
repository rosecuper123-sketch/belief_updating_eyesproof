function diagnostic_text_clip
% 字体顶部截断综合诊断程序
% 用途：在实验室电脑 (1920x1080, GTX 1070) 上运行，定位字体顶部被切掉的根因
% 使用方法：直接在 MATLAB 中运行 diagnostic_text_clip，按空格键推进各阶段
%
% 测试维度：
%   1. 系统信息采集（分辨率、PTB版本、OpenGL版本、可用字体）
%   2. TextRenderer 对比（Auto / GDI=1 / FTGL=2），每种渲染器下测试不同 y 位置
%   3. TextAntiAliasing 对比（0=关 / 1=标准 / 2=高质量）
%   4. TextBounds 度量精度对比（报告值 vs 实际渲染高度）
%   5. DrawFormattedText vs Screen('DrawText') vs 手动 MakeTexture 三种绘制路径对比
%   6. 像素级自检（读取文字区域顶部像素值，确认截断边界）
%   7. 顶部安全距离扫描（从 y=0 到 y=150，步长 10px，精确定位截断临界点）
%   8. 各字体+sizesize 组合的 ascender 像素高度测量

clear; clc; sca;

% ============================================================
% 输出目录
% ============================================================
outDir = fullfile(pwd, 'diagnostic_output');
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

diaryFile = fullfile(outDir, 'diagnostic_report.txt');
if exist(diaryFile, 'file')
    delete(diaryFile);
end
diary(diaryFile);

% 预初始化：确保 scrnMax 在任何 section 崩溃后仍可用
try
    tmpScreens = Screen('Screens');
    scrnMax = max(tmpScreens);
catch
    scrnMax = 0;  % 回退到主屏幕
end

fprintf('========================================\n');
fprintf('  字体截断综合诊断程序\n');
fprintf('  启动时间: %s\n', datestr(now));
fprintf('========================================\n\n');

% ============================================================
% SECTION 1: 系统信息
% ============================================================
fprintf('=== SECTION 1: 系统信息 ===\n\n');

try
    ptbVer = PsychtoolboxVersion;
    fprintf('[INFO] PTB 版本: %s\n', ptbVer);
catch ME
    fprintf('[ERROR] 无法获取 PTB 版本: %s\n', ME.message);
end

try
    [scrnMax, scrnIdx] = Screen('Screens');
    fprintf('[INFO] 检测到屏幕索引: %s\n', mat2str(scrnMax));
    for si = 1:length(scrnMax)
        try
            [w, h] = Screen('WindowSize', scrnMax(si));
            fprintf('[INFO]   屏幕 %d 分辨率: %d x %d\n', scrnMax(si), w, h);
        catch
            fprintf('[INFO]   屏幕 %d 无法获取分辨率\n', scrnMax(si));
        end
    end
catch ME
    fprintf('[ERROR] 无法获取屏幕信息: %s\n', ME.message);
end

try
    [~, ~] = PsychImaging('OpenWindow', scrnMax(end), [128 128 128]);
    [sw, sh] = Screen('WindowSize', scrnMax(end));
    fprintf('[INFO] PsychImaging 打开窗口分辨率: %d x %d\n', sw, sh);
    Screen('CloseAll');
catch ME
    fprintf('[ERROR] 无法打开测试窗口: %s\n', ME.message);
    try
        Screen('CloseAll');
    catch
    end
end

try
    openglInfo = opengl('data');
    fprintf('[INFO] OpenGL 信息:\n');
    fprintf('[INFO]   Vendor:   %s\n', openglInfo.Vendor);
    fprintf('[INFO]   Renderer: %s\n', openglInfo.Renderer);
    fprintf('[INFO]   Version:  %s\n', openglInfo.Version);
    fprintf('[INFO]   HWSupport: %d\n', openglInfo.HardwareSupport);
catch ME
    fprintf('[ERROR] 无法获取 OpenGL 信息: %s\n', ME.message);
    try
        openglInfo = opengl('data');
        fprintf('[INFO] OpenGL (简单): %s\n', openglInfo.Vendor);
    catch
    end
end

try
    computerInfo = computer;
    fprintf('[INFO] MATLAB 架构: %s\n', computerInfo);
    [~, maxArraySize] = computer;
    fprintf('[INFO] 最大数组大小: %s\n', maxArraySize);
catch
end

fprintf('\n');

% ============================================================
% SECTION 2: 可用字体探测
% ============================================================
fprintf('=== SECTION 2: 可用字体探测 ===\n\n');

allFonts = {'Simsun', 'SimHei', 'Microsoft YaHei', 'KaiTi', 'FangSong', ...
            'Arial', 'Helvetica', 'Times New Roman', 'Courier New', ...
            'NSimSun', 'DengXian', 'FangSong_GB2312', 'KaiTi_GB2312'};

available = {};
try
    Screen('Preference', 'SkipSyncTests', 1);
    [w, ~] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
    
    testStr = double('测试文字ABCD');
    
    for i = 1:length(allFonts)
        try
            Screen('TextFont', w, allFonts{i});
            Screen('TextSize', w, 45);
            bounds = Screen('TextBounds', w, testStr);
            h = bounds(4) - bounds(2);
            fprintf('[FONT] %-25s 可用  TextBounds高度=%d px\n', allFonts{i}, h);
            available{end+1} = allFonts{i};
        catch ME
            fprintf('[FONT] %-25s 不可用  (%s)\n', allFonts{i}, ME.message);
        end
    end
    
    Screen('Close', w);
catch ME
    fprintf('[ERROR] 字体探测失败: %s\n', ME.message);
    try
        Screen('CloseAll');
    catch
    end
end

if isempty(available)
    fprintf('[FATAL] 没有找到任何可用字体，无法继续诊断。\n');
    diary off;
    error('没有可用字体');
end

fprintf('\n共 %d 个可用字体: %s\n\n', length(available), strjoin(available, ', '));

% ============================================================
% SECTION 3: 多渲染器 + 多 y 位置 对比测试
% ============================================================
fprintf('=== SECTION 3: 多渲染器对比 ===\n');
fprintf('=== 测试目标：定位截断是否与 TextRenderer 设置相关 ===\n\n');

rendererNames = {'Auto (0)', 'GDI (1)', 'FTGL (2)'};
rendererVals  = [0, 1, 2];
testYPositions = [5, 15, 30, 50, 70, 90, 110, 140];
testSizes = [25, 35, 45, 55];
testTexts = {'测试文字ABCD', '你选择的抽奖机:', '请选择是否投币:', '中奖概率为70%'};

% 选择至少2个中文字体 + 1个英文字体测试
fontsToTest = {};
if sum(contains(available, 'Simsun')), fontsToTest{end+1} = 'Simsun'; end
if sum(contains(available, 'Microsoft YaHei')), fontsToTest{end+1} = 'Microsoft YaHei'; end
if sum(contains(available, 'SimHei')), fontsToTest{end+1} = 'SimHei'; end
if sum(contains(available, 'Arial')), fontsToTest{end+1} = 'Arial'; end
if isempty(fontsToTest), fontsToTest = available(1:min(3, length(available))); end

for ri = 1:length(rendererVals)
    rName = rendererNames{ri};
    rVal  = rendererVals(ri);
    
    fprintf('\n--- TextRenderer = %s ---\n', rName);
    
    try
        Screen('Preference', 'SkipSyncTests', 1);
        Screen('Preference', 'TextEncodingLocale', 'UTF-8');
        Screen('Preference', 'TextRenderer', rVal);
        Screen('Preference', 'TextAntiAliasing', 1);
        
        [w, Rect] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
        KbName('UnifyKeyNames');
        spaceKey = KbName('Space');
        
        [sw, sh] = Screen('WindowSize', w);
        fprintf('  窗口分辨率: %d x %d\n', sw, sh);
        
        for fi = 1:length(fontsToTest)
            fontName = fontsToTest{fi};
            fprintf('  测试字体: %s\n', fontName);
            
            for ti = 1:length(testTexts)
                tText = testTexts{ti};
                
                Screen('FillRect', w, [128 128 128]);
                Screen('TextFont', w, fontName);
                
                % 画顶部参考线
                Screen('DrawLine', w, [255 0 0], 0, 0, sw, 0, 3);
                
                % 画 y 位置参考线
                for yi = 1:length(testYPositions)
                    yp = testYPositions(yi);
                    Screen('DrawLine', w, [0 0 0], 0, yp, sw, yp, 1);
                    Screen('TextSize', w, 12);
                    DrawFormattedText(w, sprintf('%d', yp), 2, yp - 8, [255 0 0]);
                end
                
                % 按字号分组绘制（每个字号画一排）
                yStartCol = [70, 250, 430, 610];
                for si = 1:length(testSizes)
                    sz = testSizes(si);
                    Screen('TextSize', w, sz);
                    xCol = 10;
                    yCol = yStartCol(si);
                    
                    % 在同字号下，按 y 位置画多个副本
                    Screen('DrawLine', w, [255 0 255], xCol, yCol, xCol + 200, yCol, 2);
                    for yi = 1:min(6, length(testYPositions))
                        yOffset = testYPositions(yi);
                        yDraw = yCol + yOffset;
                        DrawFormattedText(w, double(sprintf('%dpt[y=%d]:%s', sz, yOffset, tText)), ...
                            xCol , yDraw, [0 0 0]);
                    end
                end
                
                Screen('Flip', w);
                
                img = Screen('GetImage', w);
                fname = sprintf('sec3_renderer%d_font%s_text%d.png', ...
                    rVal, fontName, ti);
                imwrite(img, fullfile(outDir, fname));
                fprintf('    截图: %s\n', fname);
                
                % 键盘控制（人工检查）
                fprintf('    [按空格继续下一组，按 ESC 跳过当前字体]\n');
                skipFont = false;
                while true
                    [kd, ~, kc] = KbCheck;
                    if kd
                        if kc(spaceKey)
                            break;
                        elseif kc(KbName('ESCAPE'))
                            skipFont = true;
                            break;
                        end
                    end
                    WaitSecs(0.01);
                end
                if skipFont
                    fprintf('    跳过字体 %s 剩余文本\n', fontName);
                    break;
                end
            end
        end
        
        Screen('Close', w);
        fprintf('  TextRenderer=%s 测试完成\n', rName);
        
    catch ME
        fprintf('[ERROR] TextRenderer=%s 测试崩溃: %s\n', rName, ME.message);
        fprintf('[ERROR] 堆栈: %s\n', getReport(ME, 'basic'));
        try
            Screen('CloseAll');
        catch
        end
    end
end

% ============================================================
% SECTION 4: TextAntiAliasing 对比
% ============================================================
fprintf('\n=== SECTION 4: TextAntiAliasing 对比 ===\n');
fprintf('=== 测试目标：定位截断是否与抗锯齿设置相关 ===\n\n');

aaNames  = {'关闭 (0)', '标准 (1)', '高质量 (2)'};
aaVals   = [0, 1, 2];

for ai = 1:length(aaVals)
    aaVal = aaVals(ai);
    aaName = aaNames{ai};
    
    fprintf('\n--- TextAntiAliasing = %s ---\n', aaName);
    
    try
        Screen('Preference', 'SkipSyncTests', 1);
        Screen('Preference', 'TextEncodingLocale', 'UTF-8');
        Screen('Preference', 'TextRenderer', 0);
        Screen('Preference', 'TextAntiAliasing', aaVal);
        
        [w, Rect] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
        KbName('UnifyKeyNames');
        spaceKey = KbName('Space');
        [sw, sh] = Screen('WindowSize', w);
        
        for fi = 1:min(3, length(fontsToTest))
            fontName = fontsToTest{fi};
            fprintf('  字体: %s\n', fontName);
            
            Screen('FillRect', w, [128 128 128]);
            Screen('TextFont', w, fontName);
            Screen('DrawLine', w, [255 0 0], 0, 0, sw, 0, 3);
            
            % 参考线
            for yi = 1:length(testYPositions)
                yp = testYPositions(yi);
                Screen('DrawLine', w, [0 0 0], 0, yp, sw, yp, 1);
                Screen('TextSize', w, 12);
                DrawFormattedText(w, sprintf('%d', yp), 2, yp - 8, [255 0 0]);
            end
            
            % 4个字号 * 6个y偏移，从左到右排列
            for si = 1:length(testSizes)
                sz = testSizes(si);
                Screen('TextSize', w, sz);
                baseY = 60 + (si - 1) * 200;
                Screen('DrawLine', w, [255 0 255], 10, baseY, 100, baseY, 2);
                
                for yi = 1:min(6, length(testYPositions))
                    yOff = testYPositions(yi);
                    DrawFormattedText(w, double(sprintf('%dpt@y=%d: ', sz, yOff)), ...
                        10 + (yi - 1) * 320, baseY + yOff, [0 0 0]);
                end
                
                % TextBounds 标注
                bounds = Screen('TextBounds', w, double(sprintf('%dpt@y=%d: ', sz, 0)));
                h = bounds(4) - bounds(2);
                DrawFormattedText(w, double(sprintf('BoundsH=%d', h)), 10, baseY - 30, [0 100 0]);
            end
            
            Screen('Flip', w);
            img = Screen('GetImage', w);
            fname = sprintf('sec4_aa%d_font%s.png', aaVal, fontName);
            imwrite(img, fullfile(outDir, fname));
            fprintf('    截图: %s\n', fname);
            
            fprintf('    [按空格继续]\n');
            while true
                [kd, ~, kc] = KbCheck;
                if kd && kc(spaceKey), break; end
                WaitSecs(0.01);
            end
        end
        
        Screen('Close', w);
        
    catch ME
        fprintf('[ERROR] TextAntiAliasing=%d 崩溃: %s\n', aaVal, ME.message);
        try
            Screen('CloseAll');
        catch
        end
    end
end

% ============================================================
% SECTION 5: TextBounds 度量精度测试
% ============================================================
fprintf('\n=== SECTION 5: TextBounds 度量精度 ===\n');
fprintf('=== 测试目标：TextBounds 报告的尺寸是否等于实际渲染尺寸 ===\n\n');

testFont = fontsToTest{1};
fprintf('测试字体: %s\n', testFont);

try
    Screen('Preference', 'SkipSyncTests', 1);
    Screen('Preference', 'TextEncodingLocale', 'UTF-8');
    Screen('Preference', 'TextRenderer', 0);
    Screen('Preference', 'TextAntiAliasing', 1);
    
    [w, Rect] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
    KbName('UnifyKeyNames');
    spaceKey = KbName('Space');
    [sw, sh] = Screen('WindowSize', w);
    
    Screen('TextFont', w, testFont);
    
    for sz = [25, 35, 45, 55]
        Screen('TextSize', w, sz);
        Screen('FillRect', w, [128 128 128]);
        
        for ti = 1:length(testTexts)
            tText = testTexts{ti};
            tDouble = double(tText);
            
            % TextBounds
            bounds = Screen('TextBounds', w, tDouble);
            boundsW = bounds(3) - bounds(1);
            boundsH = bounds(4) - bounds(2);
            
            fprintf('  字号=%d 文本="%s"  Bounds=(w=%d, h=%d, top=%d, bottom=%d)\n', ...
                sz, tText, boundsW, boundsH, bounds(2), bounds(4));
            
            % 在屏幕中央绘制文字
            baseX = Rect(3) * 0.1;
            baseY = Rect(4) * (0.1 + 0.15 * ti);
            
            % 画 bounds 框
            Screen('FrameRect', w, [0 255 0], ...
                [baseX + bounds(1), baseY + bounds(2), ...
                 baseX + bounds(3), baseY + bounds(4)], 2);
            
            % 画基线
            Screen('DrawLine', w, [0 0 255], baseX, baseY, baseX + boundsW, baseY, 2);
            
            % 绘制文字
            DrawFormattedText(w, tDouble, baseX, baseY, [0 0 0]);
            
            % 标注信息
            Screen('TextSize', w, 16);
            DrawFormattedText(w, ...
                double(sprintf('sz=%d Bounds(w=%d,h=%d,t=%d,b=%d)', ...
                    sz, boundsW, boundsH, bounds(2), bounds(4))), ...
                baseX, baseY - 40, [0 0 0]);
        end
        
        Screen('Flip', w);
        img = Screen('GetImage', w);
        fname = sprintf('sec5_textbounds_sz%d.png', sz);
        imwrite(img, fullfile(outDir, fname));
        fprintf('    截图: %s\n', fname);
        
        % 像素自检：检查 bounds 框内顶部几行是否有文字像素
        for ti = 1:length(testTexts)
            baseY = Rect(4) * (0.1 + 0.15 * ti);
            bounds = Screen('TextBounds', w, double(testTexts{ti}));
            baseX = Rect(3) * 0.1;
            
            yTop = round(baseY + bounds(2));
            fprintf('    文字"%s": 检查 bounds 顶部 y=%d 像素:\n', testTexts{ti}, yTop);
            for dy = [-2, -1, 0, 1, 2, 3, 4, 5]
                yy = yTop + dy;
                if yy >= 1 && yy <= size(img, 1)
                    px = squeeze(img(yy, round(baseX + 10), :))';
                    isText = ~all(px == 128);  % 灰底=128，有文字则不是灰底
                    fprintf('      y=%d px=[%3d %3d %3d] %s\n', yy, px(1), px(2), px(3), ...
                        ternary(isText, '<<< 文字像素', '(背景)'));
                end
            end
        end
        
        fprintf('    [按空格继续]\n');
        while true
            [kd, ~, kc] = KbCheck;
            if kd && kc(spaceKey), break; end
            WaitSecs(0.01);
        end
    end
    
    Screen('Close', w);
    
catch ME
    fprintf('[ERROR] TextBounds 测试崩溃: %s\n', ME.message);
    try
        Screen('CloseAll');
    catch
    end
end

% ============================================================
% SECTION 6: 三种绘制路径对比
% ============================================================
fprintf('\n=== SECTION 6: 绘制路径对比 ===\n');
fprintf('=== 测试目标：对比 DrawFormattedText / DrawText / 手动纹理  ===\n');
fprintf('=== 三种路径的顶部截断表现 ===\n\n');

try
    Screen('Preference', 'SkipSyncTests', 1);
    Screen('Preference', 'TextEncodingLocale', 'UTF-8');
    Screen('Preference', 'TextRenderer', 0);
    Screen('Preference', 'TextAntiAliasing', 1);
    
    [w, Rect] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
    KbName('UnifyKeyNames');
    spaceKey = KbName('Space');
    [sw, sh] = Screen('WindowSize', w);
    
    testFont = fontsToTest{1};
    Screen('TextFont', w, testFont);
    
    for sz = [35, 45]
        Screen('TextSize', w, sz);
        Screen('FillRect', w, [128 128 128]);
        
        for ti = 1:min(2, length(testTexts))
            tText = testTexts{ti};
            tDouble = double(tText);
            
            % 计算 TextBounds
            bounds = Screen('TextBounds', w, tDouble);
            boundsH = bounds(4) - bounds(2);
            boundsW = bounds(3) - bounds(1);
            
            sectionY = 50 + (ti - 1) * 350;
            
            % === 方法1: DrawFormattedText ===
            yMethod1 = sectionY + testYPositions(3);
            Screen('DrawLine', w, [255 0 0], 0, sectionY, sw, sectionY, 1);
            DrawFormattedText(w, double('[DrawFormattedText]'), 10, sectionY - 10, [255 0 0]);
            DrawFormattedText(w, tDouble, 50, yMethod1, [0 0 0]);
            Screen('DrawLine', w, [0 255 0], 50, yMethod1, 50 + boundsW, yMethod1, 2);
            
            % === 方法2: Screen('DrawText') ===
            yMethod2 = sectionY + testYPositions(6) + 40;
            Screen('DrawLine', w, [255 0 0], 0, yMethod2 - 45, sw, yMethod2 - 45, 1);
            DrawFormattedText(w, double('[Screen DrawText]'), 10, yMethod2 - 60, [255 0 0]);
            
            % BUG 警告: DrawText 必须在 MakeTexture 之前，否则会污染 OpenGL 状态
            % 此处测试 section 仅有 DrawText，没有 MakeTexture，所以安全
            Screen('DrawText', w, tDouble, 50, yMethod2, [0 0 0]);
            Screen('DrawLine', w, [0 0 255], 50, yMethod2, 50 + boundsW, yMethod2, 2);
            
            % === 方法3: 手动 MakeTexture (用 getframe 管道) ===
            yMethod3 = sectionY + testYPositions(6) + 110;
            Screen('DrawLine', w, [255 0 0], 0, yMethod3 - 115, sw, yMethod3 - 115, 1);
            DrawFormattedText(w, double('[手动纹理管道]'), 10, yMethod3 - 130, [255 0 0]);
            
            try
                % 使用 MATLAB figure 渲染文字 → getframe → MakeTexture
                fig = figure('Visible', 'off', 'Position', [0 0, boundsW + 40, boundsH + 40], ...
                    'Color', [0.5 0.5 0.5]);
                ax = axes('Position', [0 0 1 1], 'Visible', 'off');
                text(0.5, 0.5, tText, 'FontName', testFont, 'FontSize', sz * 0.75, ...
                    'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
                    'Color', [0 0 0], 'FontUnits', 'points');
                frame = getframe(fig);
                close(fig);
                
                tex = Screen('MakeTexture', w, frame.cdata);
                dstRect = [50, yMethod3, 50 + boundsW + 40, yMethod3 + boundsH + 40];
                Screen('BlendFunction', w, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
                Screen('DrawTexture', w, tex, [], dstRect);
                Screen('Close', tex);
                Screen('DrawLine', w, [0 0 255], 50, yMethod3, 50 + boundsW + 40, yMethod3, 2);
            catch ME_tex
                DrawFormattedText(w, double(sprintf('[纹理管道失败: %s]', ME_tex.message)), ...
                    50, yMethod3, [255 0 0]);
            end
            
            % 像素高度标注
            Screen('TextSize', w, 14);
            yInfo = sectionY + testYPositions(6) + 180;
            DrawFormattedText(w, double(sprintf('sz=%d TextBounds h=%d w=%d 字体=%s', ...
                sz, boundsH, boundsW, testFont)), 50, yInfo, [0 0 0]);
        end
        
        Screen('Flip', w);
        img = Screen('GetImage', w);
        fname = sprintf('sec6_drawpath_sz%d.png', sz);
        imwrite(img, fullfile(outDir, fname));
        fprintf('    截图: %s\n', fname);
        
        fprintf('    [按空格继续]\n');
        while true
            [kd, ~, kc] = KbCheck;
            if kd && kc(spaceKey), break; end
            WaitSecs(0.01);
        end
    end
    
    Screen('Close', w);
    
catch ME
    fprintf('[ERROR] 绘制路径测试崩溃: %s\n', ME.message);
    try
        Screen('CloseAll');
    catch
    end
end

% ============================================================
% SECTION 7: 顶部安全距离扫描（核心诊断）
% ============================================================
fprintf('\n=== SECTION 7: 顶部安全距离扫描 ===\n');
fprintf('=== 测试目标：从 y= -20 到 y=160 以 10px 步长扫描，精确定位截断临界点 ===\n\n');

try
    Screen('Preference', 'SkipSyncTests', 1);
    Screen('Preference', 'TextEncodingLocale', 'UTF-8');
    Screen('Preference', 'TextRenderer', 0);
    Screen('Preference', 'TextAntiAliasing', 1);
    
    [w, Rect] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
    KbName('UnifyKeyNames');
    spaceKey = KbName('Space');
    [sw, sh] = Screen('WindowSize', w);
    
    yScanRange = -20:10:160;
    scanSizes = [25, 35, 45, 55];
    scanTexts = {'测试', '你选择的抽奖机:', '投币', 'ABCDEFG'};
    
    for fi = 1:min(2, length(fontsToTest))
        fontName = fontsToTest{fi};
        fprintf('  字体: %s\n', fontName);
        Screen('TextFont', w, fontName);
        
        for ti = 1:min(2, length(scanTexts))
            scanText = scanTexts{ti};
            fprintf('  文本: %s\n', scanText);
            
            for si = 1:length(scanSizes)
                sz = scanSizes(si);
                Screen('TextSize', w, sz);
                Screen('FillRect', w, [128 128 128]);
                
                % 画 y 扫描网格
                for yi = 1:length(yScanRange)
                    yp = yScanRange(yi);
                    rowY = 60 + (yi - 1) * 15;
                    
                    Screen('DrawLine', w, [0 0 0], 0, rowY + 5, sw, rowY + 5, 1);
                    DrawFormattedText(w, double(sprintf('y=%d', yp)), 5, rowY - 5, [100 100 100]);
                    
                    if yp >= 0
                        DrawFormattedText(w, double(scanText), 80, rowY + yp, [0 0 0]);
                    else
                        % y < 0 意味着文字会超出屏幕顶部
                        DrawFormattedText(w, double(scanText), 80, rowY + yp, [0 0 0]);
                    end
                end
                
                Screen('Flip', w);
                img = Screen('GetImage', w);
                fname = sprintf('sec7_scan_font%s_text%d_sz%d.png', ...
                    strrep(fontName, ' ', '_'), ti, sz);
                imwrite(img, fullfile(outDir, fname));
                fprintf('    截图: %s\n', fname);
                
                % 像素自检：在每行的 y=80 位置检查顶部像素
                fprintf('    像素自检 (sz=%d, text="%s"):\n', sz, scanText);
                for yi = 1:length(yScanRange)
                    yp = yScanRange(yi);
                    rowY = 60 + (yi - 1) * 15;
                    checkY = rowY + yp;  % 文字基线位置
                    
                    % 检查基线以上几个像素（ascender 区域）
                    for dy = [-10, -5, -2, 0, 2]
                        cy = round(checkY + dy);
                        if cy >= 1 && cy <= size(img, 1)
                            px = squeeze(img(cy, 85, :))';
                            if any(px ~= 128)
                                fprintf('      y=%3d  dy=%3d  px=[%3d %3d %3d] <<< 文字\n', ...
                                    yp, dy, px(1), px(2), px(3));
                            end
                        end
                    end
                end
                
                fprintf('    [按空格继续下一字号]\n');
                while true
                    [kd, ~, kc] = KbCheck;
                    if kd && kc(spaceKey), break; end
                    WaitSecs(0.01);
                end
            end
        end
    end
    
    Screen('Close', w);
    
catch ME
    fprintf('[ERROR] 安全距离扫描崩溃: %s\n', ME.message);
    try
        Screen('CloseAll');
    catch
    end
end

% ============================================================
% SECTION 8: 模拟实验实际场景（label + 老虎机图标）
% ============================================================
fprintf('\n=== SECTION 8: 模拟实验实际布局 ===\n');
fprintf('=== 测试目标：在实验实际坐标下重现截断问题 ===\n\n');

try
    Screen('Preference', 'SkipSyncTests', 1);
    Screen('Preference', 'TextEncodingLocale', 'UTF-8');
    Screen('Preference', 'TextRenderer', 0);
    Screen('Preference', 'TextAntiAliasing', 1);
    
    [w, Rect] = Screen('OpenWindow', scrnMax(end), [128 128 128]);
    KbName('UnifyKeyNames');
    spaceKey = KbName('Space');
    [sw, sh] = Screen('WindowSize', w);
    
    % 使用实际实验中的参数
    testFonts = fontsToTest;
    actualLabelY = [50, 60, 70, 80, 90, 100, 110];
    actualTextSize = 35;  % label_fontsize
    mainTextSize = 45;    % textSize
    
    for fi = 1:min(2, length(testFonts))
        fontName = testFonts{fi};
        Screen('TextFont', w, fontName);
        
        % === 测试1: 左上角 label ===
        Screen('FillRect', w, [128 128 128]);
        Screen('DrawLine', w, [255 0 0], 0, 0, sw, 0, 3);
        
        Screen('TextSize', w, actualTextSize);
        for yi = 1:length(actualLabelY)
            ly = actualLabelY(yi);
            Screen('DrawLine', w, [0 0 0], 0, ly, sw, ly, 1);
            
            labelX = sw * 0.02;
            DrawFormattedText(w, double(sprintf('y=%d 你选择的抽奖机:', ly)), labelX, ly, [0 0 0]);
            
            % 获取 TextBounds 并画框
            bounds = Screen('TextBounds', w, double(sprintf('y=%d 你选择的抽奖机:', ly)));
            Screen('FrameRect', w, [0 0 255], ...
                [labelX + bounds(1), ly + bounds(2), ...
                 labelX + bounds(3), ly + bounds(4)], 1);
            
            % 模拟老虎机图标框
            trial_wid = 150;
            trial_hei = 179;
            Screen('FrameRect', w, [0 255 0], ...
                [labelX, ly + 46, labelX + trial_wid, ly + 46 + trial_hei], 2);
        end
        
        Screen('Flip', w);
        img = Screen('GetImage', w);
        fname = sprintf('sec8_label_layout_font%s.png', strrep(fontName, ' ', '_'));
        imwrite(img, fullfile(outDir, fname));
        fprintf('  截图: %s\n', fname);
        
        % 像素自检
        fprintf('  像素自检 (label 区域):\n');
        for yi = 1:length(actualLabelY)
            ly = actualLabelY(yi);
            for dy = [-5, -2, 0, 2, 5, 10]
                cy = ly + dy;
                if cy >= 1 && cy <= size(img, 1)
                    px = squeeze(img(cy, round(sw * 0.02) + 10, :))';
                    if any(px ~= 128)
                        fprintf('    label_y=%3d  dy=%3d  px=[%3d %3d %3d] <<<\n', ly, dy, px(1), px(2), px(3));
                    end
                end
            end
        end
        
        fprintf('    [按空格继续]\n');
        while true
            [kd, ~, kc] = KbCheck;
            if kd && kc(spaceKey), break; end
            WaitSecs(0.01);
        end
        
        % === 测试2: 全屏实际布局（含机器图标占位） ===
        % 加载机器图片（如果存在）
        imgRGBA = cell(6, 1);
        imageFiles = {'1.3.png', '2.3.png', '3.3.png', '4.3.png', '5.3.png', '6.3.png'};
        hasImages = true;
        for k = 1:6
            try
                [imgRGB, ~, alpha] = imread(imageFiles{k});
                if isempty(alpha)
                    alpha = uint8(ones(size(imgRGB, 1), size(imgRGB, 2)) * 255);
                end
                imgRGBA{k} = cat(3, imgRGB, alpha);
            catch
                hasImages = false;
                break;
            end
        end
        
        Screen('FillRect', w, [128 128 128]);
        Screen('DrawLine', w, [255 0 0], 0, 0, sw, 0, 3);
        
        % 测试 label_y = 90 (当前代码实际值)
        testLY = 90;
        labelX = sw * 0.02;
        trial_wid = 150;
        trial_hei = 179;
        trialPos = [labelX, testLY + 46, labelX + trial_wid, testLY + 46 + trial_hei];
        
        Screen('TextSize', w, actualTextSize);
        
        % 画 label
        DrawFormattedText(w, double('你选择的抽奖机:'), labelX, testLY, [0 0 0]);
        bounds = Screen('TextBounds', w, double('你选择的抽奖机:'));
        labelBoundsH = bounds(4) - bounds(2);
        labelTop = testLY + bounds(2);
        fprintf('  label 实际顶部 y=%d, Bounds 高度=%d\n', labelTop, labelBoundsH);
        
        % 画机器图标
        if hasImages
            PicTex = Screen('MakeTexture', w, imgRGBA{1});
            Screen('BlendFunction', w, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
            Screen('DrawTexture', w, PicTex, [], trialPos);
        else
            Screen('FrameRect', w, [0 255 0], trialPos, 2);
        end
        
        % 标注信息
        Screen('TextSize', w, 16);
        DrawFormattedText(w, double(sprintf('screen=%dx%d font=%s label_y=%d labelBoundsH=%d labelTop=%d', ...
            sw, sh, fontName, testLY, labelBoundsH, labelTop)), ...
            10, sh - 40, [0 0 0]);
        
        Screen('Flip', w);
        img = Screen('GetImage', w);
        fname = sprintf('sec8_full_layout_font%s.png', strrep(fontName, ' ', '_'));
        imwrite(img, fullfile(outDir, fname));
        fprintf('  截图: %s\n', fname);
        
        % 像素自检 label 区域
        fprintf('  像素自检 (%s, label_y=%d):\n', fontName, testLY);
        for dy = -5:15
            cy = testLY + dy;
            if cy >= 1 && cy <= size(img, 1)
                px = squeeze(img(cy, round(labelX + 10), :))';
                if any(px ~= 128) || dy <= 1
                    fprintf('    y=%3d  dy=%2d  px=[%3d %3d %3d] %s\n', ...
                        cy, dy, px(1), px(2), px(3), ...
                        ternary(any(px ~= 128), '<<<', ''));
                end
            end
        end
        
        if hasImages && fi == 1
            Screen('Close', PicTex);
        end
        
        fprintf('    [按空格继续]\n');
        while true
            [kd, ~, kc] = KbCheck;
            if kd && kc(spaceKey), break; end
            WaitSecs(0.01);
        end
    end
    
    Screen('Close', w);
    
catch ME
    fprintf('[ERROR] 实际布局测试崩溃: %s\n', ME.message);
    try
        Screen('CloseAll');
    catch
    end
end

% ============================================================
% 最后汇总
% ============================================================
fprintf('\n========================================\n');
fprintf('  诊断完成\n');
fprintf('  完成时间: %s\n', datestr(now));
fprintf('  所有截图保存在: %s\n', outDir);
fprintf('  本报告保存在: %s\n', diaryFile);
fprintf('========================================\n');

diary off;

% 汇总所有截图文件
fprintf('\n');
fprintf('=== 生成截图文件列表 ===\n');
d = dir(fullfile(outDir, '*.png'));
for i = 1:length(d)
    fprintf('  %s  (%d bytes)\n', d(i).name, d(i).bytes);
end
fprintf('共 %d 个截图文件\n\n', length(d));

fprintf('请将 %s 目录中的所有截图中文字顶部出现截断的发给我。\n', outDir);
fprintf('同时请检查 report.txt 中带有 "<<< 文字像素" 标记的行，\n');
fprintf('确认文字实际占用的像素区域是否超出 TextBounds 报告的范围。\n');

end

function s = ternary(cond, trueVal, falseVal)
    if cond, s = trueVal; else, s = falseVal; end
end
