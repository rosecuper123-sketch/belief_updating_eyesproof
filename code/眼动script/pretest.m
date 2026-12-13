%% 舱外行为测试程序: PrePost_Test.m
% 包含前测、待机、后测三个阶段
clear; clc; sca;

% 1. 获取被试编号 (核心关键)
prompt = {'Subject Number (必须填纯数字，如 001)'};
answer = inputdlg(prompt, 'Pre/Post Test Info', 1, {'001'});
subID_str = answer{1};
subID_num = str2double(subID_str);

% 2. 图像绑定逻辑
if mod(subID_num, 2) == 1 % 奇数被试
    img_Run1 = 1;
    img_Run2 = 2;
else                      % 偶数被试
    img_Run1 = 2;
    img_Run2 = 1;
end

try
    % 初始化 PTB
    Screen('Preference', 'SkipSyncTests', 1);
    [window, Rect] = Screen('OpenWindow', 0, [255 255 255]);
    Screen('BlendFunction', window, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    
    % 加载图片库 (假设包含多张图片)
    load('slot_images.mat', 'imgRGBA_0');
    tex_Run1 = Screen('MakeTexture', window, imgRGBA_0{img_Run1});
    tex_Run2 = Screen('MakeTexture', window, imgRGBA_0{img_Run2});

    % ====================================================
    % 阶段 1：前测 (Pre-test)
    % ====================================================
    DrawFormattedText(window, double('即将开始前测，请点击鼠标继续'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    GetClicks(window);
    
    % [调用你原始的前测/估计函数，传入 tex_Run1]
    % pre_est_R1 = RunEstimationTask(window, Rect, tex_Run1);
    
    % [调用你原始的前测/估计函数，传入 tex_Run2]
    % pre_est_R2 = RunEstimationTask(window, Rect, tex_Run2);
    
    % 保存前测数据 (以防中途断电)
    save(sprintf('Sub%s_PreTest.mat', subID_str), 'img_Run1', 'img_Run2'); % 可补充其他变量

    % ====================================================
    % 阶段 2：核磁扫描待机 (Standby)
    % ====================================================
    msg = double('前测结束！\n\n请不要关闭本程序！\n\n请带被试前往核磁机房进行扫描。\n扫描结束后，请按键盘的 [ T ] 键继续进行后测。');
    DrawFormattedText(window, msg, 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    
    % 死循环挂机，只有按下特定键（防止误触）才能进入后测
    resumeKey = KbName('T'); 
    while true
        [keyIsDown, ~, keyCode] = KbCheck;
        if keyIsDown && keyCode(resumeKey)
            break;
        elseif keyIsDown && keyCode(KbName('ESCAPE'))
            % 给主试留个紧急退出通道，但平时千万别按
            sca; return; 
        end
    end

    % ====================================================
    % 阶段 3：后测 (Post-test)
    % ====================================================
    DrawFormattedText(window, double('欢迎回来！即将开始后测，请点击鼠标继续'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    GetClicks(window);

    % [调用你原始的后测/估计函数，传入 tex_Run1]
    % post_est_R1 = RunEstimationTask(window, Rect, tex_Run1);
    
    % [调用你原始的后测/估计函数，传入 tex_Run2]
    % post_est_R2 = RunEstimationTask(window, Rect, tex_Run2);

    % 最终数据保存
    save(sprintf('Sub%s_FullBehavior.mat', subID_str), 'img_Run1', 'img_Run2'); % 补充需要保存的数据
    
    DrawFormattedText(window, double('全部实验结束！感谢参与！'), 'center', 'center', [0 0 0]);
    Screen('Flip', window);
    WaitSecs(3);
    sca;
    
catch err
    sca;
    rethrow(err);
end