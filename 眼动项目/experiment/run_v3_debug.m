function session = run_v3_debug(profile, sizeMode, fontName)
% Real EyeLink only. From the experiment directory:
% session = run_v3_debug('screens','quick');  % visual inspection
% session = run_v3_debug('timing','full');    % formal 140-trial timing test
if nargin<3, fontName='SimSun'; end
if nargin<1, profile='screens'; end
if nargin<2, sizeMode='quick'; end
assert(any(strcmp(profile,{'screens','timing'})),'profile: screens or timing');
assert(any(strcmp(sizeMode,{'quick','full'})),'sizeMode: quick or full');
here=fileparts(mfilename('fullpath'));
old=pwd; cd(here); cwdCleanup=onCleanup(@()cd(old)); %#ok<NASGU>
cfg=debugV3('init',profile,sizeMode,fontName);
session=cfg.session;
fprintf('REAL EyeLink diagnostic: %s\nOutput: %s\n',profile,session);
guard=onCleanup(@()debugV3('finish')); %#ok<NASGU>
diary(fullfile(session,'matlab_console.txt'));
diaryGuard=onCleanup(@()diary('off')); %#ok<NASGU>
try
    task();
    assert(exist(fullfile(session,'behavior.mat'),'file')==2,'Task returned before final MAT save');
    assert(exist(fullfile(session,cfg.edfName),'file')==2,'EDF missing: retrieve it from Host PC');
    debugV3('meta','RUN_COMPLETED (files exist, audit still required)');
catch ME
    debugV3('meta',['RUN_FAILED: ' ME.message]);
    fprintf(2,'%s\n',getReport(ME,'extended','hyperlinks','off'));
    try, Eyelink('StopRecording'); catch, end
    try, Eyelink('Shutdown'); catch, end
    try, sca; catch, end
    try, ShowCursor; catch, end
    fprintf(2,'Preserved test files: %s\n',session);
end
fprintf('Session: %s\n',session);
end
function task()
% The formal script begins with clear; isolate that workspace from cleanup.
experiment1_A;
end
