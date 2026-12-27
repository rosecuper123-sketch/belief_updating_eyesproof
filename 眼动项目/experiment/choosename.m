function [namesleft, selectedButton] = choosename(window, Rect, textSize, textColor, probability, round_, prevSelectedButton, imgRGBA, el, P_key)
% 修复1：初始化未定义的输出变量，防止函数返回时报错闪退
namesleft = []; 

% 初始化
isRunning = true;
currentName = '';

screens = Screen('Screens');
screenNumber = max(screens);
[Rect(3), Rect(4)] = Screen('WindowSize', screenNumber); % 直接获取物理分辨率

if round_ == 1
    selectedButton = 0;       % 第一轮无历史选择
    isFirstRound = true;
else
    selectedButton = prevSelectedButton; % 从输入参数获取上一轮选择
    isFirstRound = false;
end

if isempty(selectedButton) || round_ == 1
    selectedButton = 0;
    isFirstRound = true;
end

% 屏幕像素
[screenX, screenY] = Screen('WindowSize', window);

% 自适应图片参数（根据屏幕宽度按比例计算）
totalImages = 6;
buttonWidth = 250;                        % 固定像素宽度
buttonHeight = round(buttonWidth * 4620 / 3864); % 锁定 3864x4620 的原始比例
spacing = round(screenX * 0.015);         % 图片间距
buttonWidth1 = round(screenX * 0.1);      % 确认按钮宽度
buttonHeight1 = round(buttonWidth1 * 0.5);% 确认按钮高度

% 计算水平居中排列的起始位置
totalWidthNeeded = totalImages * buttonWidth + (totalImages-1) * spacing;
startX = (Rect(3) - totalWidthNeeded) / 2;  

% 图片位置
imagePositions = zeros(6, 4);
for i = 1:6
    x1 = startX + (i-1) * (buttonWidth + spacing);
    y1 = Rect(4)/2 - buttonHeight/2; 
    x2 = x1 + buttonWidth;
    y2 = y1 + buttonHeight;
    imagePositions(i, :) = [x1, y1, x2, y2];
end

% 按钮位置
buttonSpacing = round(screenY * 0.05);  
buttonPositions = zeros(6, 4);
for i = 1:6
    btnX1 = imagePositions(i, 1) + (buttonWidth - buttonWidth1)/2;
    btnY1 = imagePositions(i, 4) + buttonSpacing; 
    btnX2 = btnX1 + buttonWidth1;
    btnY2 = btnY1 + buttonHeight1;                        
    
    buttonPositions(i, :) = [btnX1, btnY1, btnX2, btnY2];
end

ShowCursor('Arrow', window);

% ======== 眼动打标：选择机器阶段开始 ========
Eyelink('Message', 'CHOOSENAME_PHASE_START');
% =============================================

% 修复2：将 EyeLink 绘制指令移出循环，仅绘制一次！
for i = 1:6
    if ~isFirstRound && i == selectedButton
        continue;  
    end
    Eyelink('Command', 'draw_box %d %d %d %d 15', ...
        round(buttonPositions(i,1)), round(buttonPositions(i,2)), ...
        round(buttonPositions(i,3)), round(buttonPositions(i,4)));
end

while isRunning
    % 绘制顶部文本
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('请选择一台抽奖机：'), 'center', Rect(4) * 0.2, textColor);
    
    % 绘制6张不同的老虎机图片
    for i = 1:6
        if ~isFirstRound && i == selectedButton
            continue;  
        end
        PicTexture = Screen('MakeTexture', window, imgRGBA{i});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, PicTexture, [], imagePositions(i, :));
        Screen('Close', PicTexture); 
    end

    % 绘制扁平化确认按钮（灰底黑框黑字）
    for i = 1:6
        if ~isFirstRound && i == selectedButton
            continue;  
        end
        Screen('FillRect', window, [128 128 128], buttonPositions(i, :));
        Screen('FrameRect', window, [0 0 0], buttonPositions(i, :), 3);
        DrawFormattedText(window, double('确认'), 'center', 'center', [0 0 0], [], [], [], [], [], buttonPositions(i, :));
    end

    [x, y, buttons] = GetMouse(window);
    if any(buttons)
        for i = 1:6
            if ~isFirstRound && i == selectedButton
                continue;
            end
            % 检查点击区域
            if x >= buttonPositions(i,1) && x <= buttonPositions(i,3) && ...
               y >= buttonPositions(i,2) && y <= buttonPositions(i,4)
                
                selectedButton = i;
                isRunning = false;
                isFirstRound = false; 
                HideCursor;
                selectedProbability = probability; 
                
                % ======== 眼动打标：机器已选择 ========
                Eyelink('Message', sprintf('CHOOSENAME_MACHINE_SELECTED_%d', selectedButton));
                % ========================================
                break;
            end
        end
    end
    
    % 允许实验员按 P 键重新校准
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown && keyCode(P_key)
        EyelinkDoTrackerSetup(el);
        KbWait;
        % ===== Display PC Reclaim (P0) =====
        Screen('FillRect', window, [128 128 128]);
        Screen('Flip', window);
        % ===================================
    end
    
    % 显示屏幕内容
    Screen('Flip', window);
    debugV3('capture',window,sprintf('round%d_machine_select',round_));
end

% 显示本轮合作概率
DrawFormattedText(window, double('本轮你选择的抽奖机中奖概率为:'), 'center', Rect(4) * 0.3, textColor);
prob = sprintf('%d%%', selectedProbability);
Screen('TextStyle', window, 1);
Screen('TextSize', window, 55);

DrawFormattedText(window, double(prob), 'center', Rect(4) * 0.43, textColor);
Screen('TextStyle', window, 0);
Screen('TextSize', window, textSize);
DrawFormattedText(window, double('按空格键进入下一步'), 'center', Rect(4) * 0.6, textColor);
Screen('Flip', window);
debugV3('capture',window,sprintf('round%d_prior',round_));

% 修复3：清空残余按键，并加入延时释放 CPU
WaitSecs(0.3);
while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('Space'))
            break;
        elseif keyCode(P_key)  
            EyelinkDoTrackerSetup(el);
            KbWait;
            % ===== Display PC Reclaim (P0) =====
            Screen('FillRect', window, [128 128 128]);
            Screen('Flip', window);
            % ===================================
        end
    end
    WaitSecs(0.01); % 极其重要：防止 CPU 100% 占用导致卡死
end

end
