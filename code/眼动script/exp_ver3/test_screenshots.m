function test_screenshots
% 诊断脚本：在实验室电脑上用 auto-mode 跑全流程截图
% USAGE: 打开MATLAB, cd到exp_ver3, 命令行输入 test_screenshots

clear; clc; sca;

fprintf('=== SCREENSHOT DIAGNOSTIC START ===\n');

outDir = fullfile(pwd, 'test_screenshots');
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

function saveShot(fname)
    img = Screen('GetImage', window);
    imwrite(img, fullfile(outDir, fname));
    fprintf('  -> Saved: %s\n', fname);
end

try
    % ===================================================
    % PTB 初始化
    % ===================================================
    fprintf('[0] PTB init...\n');
    Screen('Preference', 'SkipSyncTests', 1);
    Screen('Preference', 'TextEncodingLocale', 'UTF-8');
    [window, Rect] = PsychImaging('OpenWindow', 0, [128 128 128]);
    KbName('UnifyKeyNames');
    Screen('TextFont', window, 'Simsun');
    [screenX, screenY] = Screen('WindowSize', window);
    [xcenter, ycenter] = WindowCenter(window);
    HideCursor;
    fprintf('  Resolution: %d x %d\n', screenX, screenY);
    
    % ===================================================
    % 加载图片
    % ===================================================
    fprintf('[0] Loading images...\n');
    imageFiles = {'1.3.png', '2.3.png', '3.3.png', '4.3.png', '5.3.png', '6.3.png'};
    imgRGBA = cell(6, 1);
    for k = 1:6
        [imgRGB, ~, alpha] = imread(imageFiles{k});
        if isempty(alpha)
            alpha = uint8(ones(size(imgRGB, 1), size(imgRGB, 2)) * 255);
        end
        imgRGBA{k} = cat(3, imgRGB, alpha);
    end
    fprintf('  %d images loaded\n', numel(imgRGBA));
    fprintf('  imgRGBA class: %s\n', class(imgRGBA));
    
    % ===================================================
    % 公共参数 (与 experiment1_A.m 一致)
    % ===================================================
    textColor = [0 0 0];
    textSize = 65;
    label_fontsize = 50;
    label_x = Rect(3) * 0.02;
    label_y = Rect(4) * 0.05;
    trial_wid = 150;
    trial_hei = 179;
    trial_pos = [label_x, label_y + 46, label_x + trial_wid, label_y + 46 + trial_hei];
    xStart = screenX * 0.2;
    xEnd = screenX * 0.8;
    yPosition = screenY * 0.5;
    positions = [0.25 0.5 0.75];
    labelStrs = {'25%', '50%', '75%'};
    confirmBtnX = 4 * Rect(3) / 5;
    confirmBtnY = Rect(4) / 3;
    confirmBtnW = 300;
    confirmBtnH = 150;
    buttonWidth = 300;
    buttonHeight = 150;
    
    % ===================================================
    % 1. 欢迎页
    % ===================================================
    fprintf('[1] Welcome...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('欢迎参与本次抽奖投注游戏！'), 'center', Rect(4)*0.25, textColor);
    DrawFormattedText(window, double('你将扮演一位抽奖机玩家进行多轮游戏'), 'center', Rect(4)*0.35, textColor);
    DrawFormattedText(window, double('你的目的是利用有限的抽奖机互动机会获取尽可能多的代币'), 'center', Rect(4)*0.45, textColor);
    DrawFormattedText(window, double('你需要在每轮游戏前选择一个未知概率的抽奖机'), 'center', Rect(4)*0.55, textColor);
    DrawFormattedText(window, double('按空格键进入游戏'), 'center', Rect(4)*0.75, textColor);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('01_welcome.png');
    
    % ===================================================
    % 2. 选机器页
    % ===================================================
    fprintf('[2] Machine selection...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('请选择一台抽奖机：'), 'center', Rect(4)*0.2, textColor);
    
    btw = 250;
    bth = round(btw * 4620 / 3864);
    spacing = round(screenX * 0.015);
    btw1 = round(screenX * 0.1);
    bth1 = round(btw1 * 0.5);
    totalW = 6 * btw + 5 * spacing;
    startX = (Rect(3) - totalW) / 2;
    
    for i = 1:6
        x1 = startX + (i-1) * (btw + spacing);
        y1 = Rect(4)/2 - bth/2;
        tex = Screen('MakeTexture', window, imgRGBA{i});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, tex, [], [x1, y1, x1+btw, y1+bth]);
        Screen('Close', tex);
        
        btnX1 = x1 + (btw - btw1)/2;
        btnY1 = y1 + bth + round(screenY * 0.05);
        Screen('FillRect', window, [128 128 128], [btnX1, btnY1, btnX1+btw1, btnY1+bth1]);
        Screen('FrameRect', window, [0 0 0], [btnX1, btnY1, btnX1+btw1, btnY1+bth1], 3);
        DrawFormattedText(window, double('确认'), 'center', 'center', [0 0 0], [], [], [], [], [], [btnX1, btnY1, btnX1+btw1, btnY1+bth1]);
    end
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('02_choosename.png');
    
    % ===================================================
    % 3. 前测数轴 + 确认按钮
    % ===================================================
    fprintf('[3] Pre-test axis...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, 65);
    Screen('DrawLine', window, [0 0 0], xStart, yPosition, xEnd, yPosition, 5);
    DrawFormattedText(window, '0%', xStart, yPosition + 60, [0 0 0]);
    DrawFormattedText(window, '100%', xEnd - 50, yPosition + 60, [0 0 0]);
    for i = 1:length(positions)
        xPos = xStart + (xEnd - xStart) * positions(i);
        Screen('DrawLine', window, [0 0 0], xPos, yPosition - 15, xPos, yPosition, 5);
        DrawFormattedText(window, labelStrs{i}, xPos - 20, yPosition + 60, [0 0 0]);
    end
    DrawFormattedText(window, double('请估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);
    Screen('FillRect', window, [128 128 128], [confirmBtnX, confirmBtnY, confirmBtnX+confirmBtnW, confirmBtnY+confirmBtnH]);
    Screen('FrameRect', window, [0 0 0], [confirmBtnX, confirmBtnY, confirmBtnX+confirmBtnW, confirmBtnY+confirmBtnH], 3);
    tb = Screen('TextBounds', window, double('确认'));
    DrawFormattedText(window, double('确认'), confirmBtnX+(confirmBtnW-(tb(3)-tb(1)))/2, confirmBtnY+(confirmBtnH-(tb(4)-tb(2)))/2+40, [0 0 0]);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('03_pretest_axis.png');
    
    % ===================================================
    % 4. 规则过渡页
    % ===================================================
    fprintf('[4] Rules...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('开始游戏前，请先认真查看游戏规则：'), 'center', Rect(4)*0.3, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为中奖，代币将翻倍返还'), 'center', Rect(4)*0.35, textColor);
    DrawFormattedText(window, double('若你选择投入一枚代币，且开奖结果为未中奖，将消耗一枚代币'), 'center', Rect(4)*0.4, textColor);
    DrawFormattedText(window, double('若你在本次互动中不投币，代币总数不会发生改变'), 'center', Rect(4)*0.45, textColor);
    DrawFormattedText(window, double('你的游戏本金为100枚代币'), 'center', Rect(4)*0.5, textColor);
    DrawFormattedText(window, double('你需要尽可能获得更多代币'), 'center', Rect(4)*0.55, textColor);
    DrawFormattedText(window, double('按空格键开始游玩'), 'center', Rect(4)*0.7, textColor);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('04_rules.png');
    
    % ===================================================
    % 5. 注视十字 (与 WaitFixation 一致)
    % ===================================================
    fprintf('[5] Fixation cross...\n');
    Screen('FillRect', window, [128 128 128]);
    armLen = 35;
    crossCoords = [xcenter-armLen, xcenter+armLen, xcenter, xcenter;
                    ycenter, ycenter, ycenter-armLen, ycenter+armLen];
    Screen('DrawLines', window, crossCoords, 4, [0 0 0]);
    Screen('TextSize', window, 30);
    DrawFormattedText(window, double('请注视屏幕中央的十字'), 'center', ycenter + 100, [0 0 0]);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('05_fixation.png');
    
    % ===================================================
    % 6. 无反馈决策页 (noresponse Phase 2)
    % ===================================================
    fprintf('[6] No-response decision...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    tex = Screen('MakeTexture', window, imgRGBA{1});
    Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    Screen('DrawTexture', window, tex, [], trial_pos);
    DrawFormattedText(window, double('请选择是否投币:'), 'center', Rect(4)*0.4, textColor);
    
    % 投币按钮
    bx1 = Rect(3)*0.3 - buttonWidth/2;  by1 = Rect(4)*0.6 - buttonHeight/2;
    bx2 = Rect(3)*0.3 + buttonWidth/2;  by2 = Rect(4)*0.6 + buttonHeight/2;
    Screen('FillRect', window, [128 128 128], [bx1, by1, bx2, by2]);
    Screen('FrameRect', window, [0 0 0], [bx1, by1, bx2, by2], 3);
    Screen('TextSize', window, textSize);
    btb = Screen('TextBounds', window, double('投币'));
    DrawFormattedText(window, double('投币'), bx1+(buttonWidth-(btb(3)-btb(1)))/2, by1+30+(buttonHeight-(btb(4)-btb(2)))/2, [0 0 0]);
    % 不投币按钮
    nx1 = Rect(3)*0.7 - buttonWidth/2;  ny1 = Rect(4)*0.6 - buttonHeight/2;
    nx2 = Rect(3)*0.7 + buttonWidth/2;  ny2 = Rect(4)*0.6 + buttonHeight/2;
    Screen('FillRect', window, [128 128 128], [nx1, ny1, nx2, ny2]);
    Screen('FrameRect', window, [0 0 0], [nx1, ny1, nx2, ny2], 3);
    btb = Screen('TextBounds', window, double('不投币'));
    DrawFormattedText(window, double('不投币'), nx1+(buttonWidth-(btb(3)-btb(1)))/2, ny1+30+(buttonHeight-(btb(4)-btb(2)))/2, [0 0 0]);
    
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('06_noresponse_decision.png');
    Screen('Close', tex);
    
    % ===================================================
    % 7. 无反馈回应页 (noresponse Phase 3)
    % ===================================================
    fprintf('[7] No-response feedback...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('你选择了投币'), 'center', Rect(4)*0.4, textColor);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    tex = Screen('MakeTexture', window, imgRGBA{1});
    Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    Screen('DrawTexture', window, tex, [], trial_pos);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('07_noresponse_feedback.png');
    Screen('Close', tex);
    
    % ===================================================
    % 8. 有反馈决策页 (response Phase 2)
    % ===================================================
    fprintf('[8] Response decision...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    tex = Screen('MakeTexture', window, imgRGBA{1});
    Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    Screen('DrawTexture', window, tex, [], trial_pos);
    DrawFormattedText(window, [double('总代币数：'), double('100')], 2*Rect(3)/3, Rect(4)/5, textColor);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('请选择是否投币:'), 'center', Rect(4)*0.4, textColor);
    
    Screen('FillRect', window, [128 128 128], [bx1, by1, bx2, by2]);
    Screen('FrameRect', window, [0 0 0], [bx1, by1, bx2, by2], 3);
    btb = Screen('TextBounds', window, double('投币'));
    DrawFormattedText(window, double('投币'), bx1+(buttonWidth-(btb(3)-btb(1)))/2, by1+30+(buttonHeight-(btb(4)-btb(2)))/2, [0 0 0]);
    Screen('FillRect', window, [128 128 128], [nx1, ny1, nx2, ny2]);
    Screen('FrameRect', window, [0 0 0], [nx1, ny1, nx2, ny2], 3);
    btb = Screen('TextBounds', window, double('不投币'));
    DrawFormattedText(window, double('不投币'), nx1+(buttonWidth-(btb(3)-btb(1)))/2, ny1+30+(buttonHeight-(btb(4)-btb(2)))/2, [0 0 0]);
    
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('08_response_decision.png');
    Screen('Close', tex);
    
    % ===================================================
    % 9. 有反馈结果页 (response Phase 3)
    % ===================================================
    fprintf('[9] Response feedback...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, textSize);
    tex = Screen('MakeTexture', window, imgRGBA{1});
    Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    Screen('DrawTexture', window, tex, [], trial_pos);
    DrawFormattedText(window, [double('你选择'), double('投注')], 'center', Rect(4)*0.4, textColor);
    DrawFormattedText(window, double('开奖结果为中奖'), 'center', Rect(4)*0.45, textColor);
    DrawFormattedText(window, [double('你'), double('获得'), double('1'), double('枚代币')], 'center', Rect(4)*0.5, textColor);
    DrawFormattedText(window, [double('总代币数：'), double('101')], 2*Rect(3)/3, Rect(4)/5, textColor);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('09_response_feedback.png');
    Screen('Close', tex);
    
    % ===================================================
    % 10. 后测数轴 + 机器图标
    % ===================================================
    fprintf('[10] Post-test with icon...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, 65);
    Screen('DrawLine', window, [0 0 0], xStart, yPosition, xEnd, yPosition, 5);
    DrawFormattedText(window, '0%', xStart, yPosition + 60, [0 0 0]);
    DrawFormattedText(window, '100%', xEnd - 50, yPosition + 60, [0 0 0]);
    for i = 1:length(positions)
        xPos = xStart + (xEnd - xStart) * positions(i);
        Screen('DrawLine', window, [0 0 0], xPos, yPosition - 15, xPos, yPosition, 5);
        DrawFormattedText(window, labelStrs{i}, xPos - 20, yPosition + 60, [0 0 0]);
    end
    DrawFormattedText(window, double('请再次估计该抽奖机的中奖概率'), 'center', yPosition - 300, [0 0 0]);
    Screen('TextSize', window, label_fontsize);
    DrawFormattedText(window, double('你选择的抽奖机:'), label_x, label_y, textColor);
    Screen('TextSize', window, textSize);
    tex = Screen('MakeTexture', window, imgRGBA{1});
    Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    Screen('DrawTexture', window, tex, [], trial_pos);
    Screen('Close', tex);
    Screen('FillRect', window, [128 128 128], [confirmBtnX, confirmBtnY, confirmBtnX+confirmBtnW, confirmBtnY+confirmBtnH]);
    Screen('FrameRect', window, [0 0 0], [confirmBtnX, confirmBtnY, confirmBtnX+confirmBtnW, confirmBtnY+confirmBtnH], 3);
    tb = Screen('TextBounds', window, double('确认'));
    DrawFormattedText(window, double('确认'), confirmBtnX+(confirmBtnW-(tb(3)-tb(1)))/2, confirmBtnY+(confirmBtnH-(tb(4)-tb(2)))/2+40, [0 0 0]);
    Screen('Flip', window);
    WaitSecs(0.5);
    saveShot('10_posttest_with_icon.png');
    
    % ===================================================
    % 11. 结束页（含分辨率）
    % ===================================================
    fprintf('[11] End...\n');
    Screen('FillRect', window, [128 128 128]);
    Screen('TextSize', window, 65);
    DrawFormattedText(window, double('实验结束'), 'center', Rect(4)*0.3, [0 0 0]);
    DrawFormattedText(window, double('感谢参与'), 'center', Rect(4)*0.35, [0 0 0]);
    DrawFormattedText(window, double(sprintf('分辨率: %d x %d', screenX, screenY)), 'center', Rect(4)*0.5, [0 0 0]);
    Screen('Flip', window);
    WaitSecs(1.0);
    saveShot('11_end.png');
    
    % ===================================================
    % 清理
    % ===================================================
    sca;
    ShowCursor;
    fprintf('========================================\n');
    fprintf('ALL DONE.\n');
    fprintf('Resolution: %d x %d\n', screenX, screenY);
    fprintf('Screenshots saved to: %s\n', outDir);
    fprintf('========================================\n');
    
catch ME
    sca;
    ShowCursor;
    fprintf('!!! CRASH !!!\n');
    fprintf('  Error: %s\n', ME.message);
    for k = 1:min(5, length(ME.stack))
        fprintf('    -> %s line %d\n', ME.stack(k).name, ME.stack(k).line);
    end
    rethrow(ME);
end
end
