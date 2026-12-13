function [namesleft, selectedButton] = choosename(window, Rect, names, textSize, textColor, probability, round_, prevSelectedButton, imgRGBA, el, P_key)
% 初始化
isRunning = true;
currentName = '';
namesleft = names; % 初始化剩余名字名单

screens = Screen('Screens');
screenNumber = max(screens);
[Rect(3), Rect(4)] = Screen('WindowSize', screenNumber); % 直接获取物理分辨率

%persistent selectedButton isFirstRound;


if round_ == 1
    selectedButton = 0;       % 第一轮无历史选择
    isFirstRound = true;
else
    selectedButton = prevSelectedButton; % 从输入参数获取上一轮选择
    isFirstRound = false;
end


if isempty(selectedButton)|round_==1
    selectedButton = 0;
    isFirstRound = true;
end

% 屏幕像素
[screenX, screenY] = Screen('WindowSize', window);

% 自适应图片参数（根据屏幕宽度按比例计算）
totalImages = 6;
buttonWidth = 250;                        % 固定像素宽度（适应 3864x4620 比例）
buttonHeight = round(buttonWidth * 4620 / 3864); % 锁定 3864x4620 的原始比例
spacing = round(screenX * 0.015);         % 图片间距 = 屏幕宽度的 1.5%（正间距，防止重叠）
buttonWidth1 = round(screenX * 0.1);      % 确认按钮宽度 = 屏幕宽度的 10%
buttonHeight1 = round(buttonWidth1 * 0.5);% 确认按钮高度 = 其宽度的 50%

% 计算水平居中排列的起始位置
totalWidthNeeded = totalImages * buttonWidth + (totalImages-1) * spacing;
startX = (Rect(3) - totalWidthNeeded) / 2;  % 水平居中起点

% 图片位置
imagePositions = zeros(4, 4);
for i = 1:6
    x1 = startX + (i-1) * (buttonWidth + spacing);
    y1 = Rect(4)/2 - buttonHeight/2; % 垂直居中并上移150像素
    x2 = x1 + buttonWidth;
    y2 = y1 + buttonHeight;
    imagePositions(i, :) = [x1, y1, x2, y2];
end

% 按钮位置
buttonSpacing = round(screenY * 0.05);  % 按钮与图片间距 = 屏幕高度的 5%
buttonPositions = zeros(4, 4);
for i = 1:6
    % 水平位置与图片对齐，垂直位置在图片下方
    btnX1 = imagePositions(i, 1)+(buttonWidth-buttonWidth1)/2;% 与图片左对齐
    btnY1 = imagePositions(i, 4) + buttonSpacing; % 图片底部 + 间距
    btnX2 = btnX1 + buttonWidth1;
    btnY2 = btnY1 + buttonHeight1;                        % 按钮高度设为100像素
    
    buttonPositions(i, :) = [btnX1, btnY1, btnX2, btnY2];
end

ShowCursor('Arrow',window);

% ======== 眼动打标：选择机器阶段开始 ========
Eyelink('Message', 'CHOOSENAME_PHASE_START');
% =============================================

while isRunning
    % 绘制顶部文本
    Screen('TextSize', window, textSize);
    DrawFormattedText(window, double('请选择一台抽奖机：'), 'center', Rect(4) * 0.2, textColor);
    

    % 绘制6张不同的老虎机图片
    for i = 1:6
        if ~isFirstRound && i == selectedButton
            continue;  % 跳过第一轮选择的图片
        end
        % 创建带有Alpha通道的纹理
        PicTexture = Screen('MakeTexture', window, imgRGBA{i});
        Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        Screen('DrawTexture', window, PicTexture, [], imagePositions(i, :));
        Screen('Close', PicTexture); % 
    end


    % 绘制扁平化确认按钮（灰底黑框黑字）
    for i = 1:6
        if ~isFirstRound && i == selectedButton
            continue;  % 跳过第一轮选择的按钮
        end
        Screen('FillRect', window, [128 128 128], buttonPositions(i, :));
        Screen('FrameRect', window, [0 0 0], buttonPositions(i, :), 3);
        DrawFormattedText(window, double('确认'), 'center', 'center', [0 0 0], [], [], [], [], [], buttonPositions(i, :));
        % ===== Host PC UI 绘制：每个确认按钮线框 =====
        Eyelink('Command', 'draw_box %d %d %d %d 15', ...
            round(buttonPositions(i,1)), round(buttonPositions(i,2)), ...
            round(buttonPositions(i,3)), round(buttonPositions(i,4)));
        % ==============================================
    end


    [x, y, buttons] = GetMouse(window);
    if any(buttons)
        for i = 1:6
        % 跳过已隐藏的按钮
            if ~isFirstRound && i == selectedButton
                continue;
            end
        % 检查点击区域是否在按钮范围内
            if x >= buttonPositions(i,1) && x <= buttonPositions(i,3) && ...
               y >= buttonPositions(i,2) && y <= buttonPositions(i,4)
                if isFirstRound
                    selectedButton = i;    % 记录第一轮选择
                    isFirstRound = false; % 进入第二轮
                    isRunning = false;    % 结束当前循环
                    HideCursor;
                    selectedProbability = probability; % 假设概率是预设的
                else
                % 处理第二轮选择（例如记录概率）
                    isRunning = false;
                    selectedButton = i;
                    HideCursor;
                    selectedProbability = probability; % 假设概率是预设的
                end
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
    end
    
    % 显示屏幕内容
    Screen('Flip', window);
end

% 显示本轮合作概率
DrawFormattedText(window, double('本轮你选择的抽奖机中奖概率为:'), 'center', Rect(4) * 0.3, textColor);
prob = sprintf('%d%%', selectedProbability);
Screen('TextStyle', window, 1); % 1表示加粗
Screen('TextSize', window, 100); % 设置文本大小（以像素为单位）

DrawFormattedText(window, double(prob), 'center', Rect(4) * 0.43, textColor);
Screen('TextSize', window, 65);%恢复原来大小
% 显示按空格键进入下一步
DrawFormattedText(window, double('按空格键进入下一步'), 'center', Rect(4) * 0.6, textColor);
Screen('Flip', window);

% 等待按键输入
while true
    [keyIsDown, ~, keyCode] = KbCheck;
    if keyIsDown
        if keyCode(KbName('Space'))
            break;
        elseif keyCode(P_key)  % 实验员按P键重新校准
            EyelinkDoTrackerSetup(el);
            KbWait;
        end
    end
end



function DrawButtonText(window, text, buttonX, buttonY, buttonWidth, buttonHeight, textSize, textColor)
% 设置文本大小
Screen('TextSize', window, textSize);
% 获取文本边界
textBounds = Screen('TextBounds', window, text);
textWidth = textBounds(3) - textBounds(1);
textHeight = textBounds(4) - textBounds(2);
% 计算文本位置，使其在按钮中央
textPosX = buttonX + (buttonWidth - textWidth) / 2;
textPosY = buttonY + (buttonHeight - textHeight) / 2;
% 绘制文本
DrawFormattedText(window, text, textPosX, textPosY, textColor);
end
end
