% test_crash_debug.m
% 按照 debugMP.md 的拆分排除法，在 noresponse→response 边界插入诊断
% 使用 auto-mode（跳过交互，用 WaitSecs 代替）

clear; clc; sca;

fprintf('=== DEBUG START ===\n');
fprintf('Step 1: PTB init...\n');

Screen('Preference', 'SkipSyncTests', 1);
Screen('Preference', 'TextEncodingLocale', 'UTF-8');
dummymode = 1;

imageFiles = {'1.3.png', '2.3.png', '3.3.png', '4.3.png', '5.3.png', '6.3.png'};
imgRGBA_0 = cell(6, 1);
for k = 1:6
    [imgRGB, ~, alpha] = imread(imageFiles{k});
    if isempty(alpha)
        alpha = uint8(ones(size(imgRGB, 1), size(imgRGB, 2)) * 255);
    end
    imgRGBA_0{k} = cat(3, imgRGB, alpha);
end

[window, Rect] = PsychImaging('OpenWindow', 0, [128 128 128]);
KbName('UnifyKeyNames');
Screen('TextFont', window, 'Simsun');

el = EyelinkInitDefaults(window);
el.backgroundcolour = [128 128 128];
el.foregroundcolour = [0 0 0];
el.msgfontcolour = [0 0 0];
el.targetbeep = 0;
el.calibrationtargetsize = 2.5;
el.calibrationtargetwidth = 1;
EyelinkUpdateDefaults(el);

if EyelinkInit(dummymode, 1) ~= 0
    Eyelink('Command', 'sample_rate = 1000');
    fprintf('Step 2: EyeLink dummy init OK\n');
else
    error('Eyelink Init failed');
end

[screenX, screenY] = Screen('WindowSize', window);
[xcenter, ycenter] = WindowCenter(window);
fixeyelength = round(screenY * 0.12);
fixation_duration_threshold = 0.5;
P_key = KbName('P');

fprintf('Step 3: Test params set\n');
fprintf('  screenX=%d, screenY=%d, xcenter=%d, ycenter=%d\n', screenX, screenY, xcenter, ycenter);
fprintf('  fixeyelength=%d, fixdur=%.1f\n', fixeyelength, fixation_duration_threshold);

% 模拟选机器
selectedButton1 = 1;
prob1 = 70;

fprintf('Step 4: Calling noresponse...\n');

try
    fprintf('  [noresponse start]\n');
    Eyelink('StartRecording');
    WaitSecs(0.1);
    fprintf('  [recording started]\n');
    
    [nores1] = noresponse(window, Rect, prob1, selectedButton1, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold);
    
    fprintf('  [noresponse DONE, nores1 size=%dx%d]\n', size(nores1));
    fprintf('Step 5: noresponse completed OK\n');
    
catch ME
    fprintf('!!! CRASH in noresponse !!!\n');
    fprintf('  Error: %s\n', ME.message);
    fprintf('  Stack: %s line %d\n', ME.stack(1).name, ME.stack(1).line);
    sca;
    rethrow(ME);
end

fprintf('Step 6: Calling response...\n');

try
    fprintf('  [response start] round1=20\n');
    [haveres1, totalScore1] = response(window, Rect, prob1, 20, prob1, selectedButton1, imgRGBA_0, el, P_key, xcenter, ycenter, fixeyelength, fixation_duration_threshold);
    
    fprintf('  [response DONE, haveres1 size=%dx%d, score=%d]\n', size(haveres1), totalScore1);
    
catch ME
    fprintf('!!! CRASH in response !!!\n');
    fprintf('  Error: %s\n', ME.message);
    fprintf('  Stack: %s line %d\n', ME.stack(1).name, ME.stack(1).line);
    for k = 1:min(5, length(ME.stack))
        fprintf('    -> %s line %d\n', ME.stack(k).name, ME.stack(k).line);
    end
    sca;
    rethrow(ME);
end

fprintf('Step 7: Done, stopping recording...\n');
Eyelink('StopRecording');
Eyelink('CloseFile');
Eyelink('ShutDown');

sca;
fprintf('=== DEBUG END (ALL OK) ===\n');
