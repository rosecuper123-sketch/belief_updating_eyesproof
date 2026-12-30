function test_drift_v331()
% Isolated MATLAB unit test. Run before connecting EyeLink, in idle MATLAB.
% No actual PTB/EyeLink commands; stubs verified before test execution.
global V331MOCK
original = pwd;
root=tempname; mkdir(root);
cleanup=onCleanup(@()restoreTest(original,root)); %#ok<NASGU>
copyfile(fullfile(fileparts(mfilename('fullpath')),'runBlockDriftCorrection.m'),root);
stub(root,'Eyelink',{ ...
    'function varargout=Eyelink(op,varargin)', ...
    'global V331MOCK', ...
    'V331MOCK.ops{end+1}=op;', ...
    'if strcmp(op,''DriftCorrStart'')', ...
    '  assert(isequal(cell2mat(varargin),[960 540 1 1 0]),''Wrong native parameters'');', ...
    '  if V331MOCK.driftError, error(''Mock:Drift'',''injected drift error''); end', ...
    '  varargout{1}=V331MOCK.status;', ...
    'elseif strcmp(op,''Message'')', ...
    '  V331MOCK.messages{end+1}=varargin{1};', ...
    '  if V331MOCK.endError && ~isempty(strfind(varargin{1},''_DRIFT_CORR_END'')), error(''Mock:Message'',''injected marker error''); end', ...
    'else, error(''Unexpected EyeLink operation''); end', ...
    'end'});
stub(root,'KbCheck',{ ...
    'function [down,t,k]=KbCheck', ...
    'global V331MOCK', ...
    'assert(~isempty(V331MOCK.keys),''Mock key sequence exhausted'');', ...
    'code=V331MOCK.keys(1); V331MOCK.keys(1)=[];', ...
    'k=false(1,256); if code>0, k(code)=true; end', ...
    'down=any(k);t=0;', ...
    'end'});
stub(root,'KbName',{'function n=KbName(name)','if strcmpi(name,''ESCAPE''), n=1; elseif strcmpi(name,''Space''), n=2; else, n=3; end','end'});
stub(root,'Screen',{'function Screen(varargin)','end'});
stub(root,'WaitSecs',{'function WaitSecs(varargin)','end'});
stub(root,'DrawFormattedText',{'function DrawFormattedText(varargin)','end'});
stub(root,'debugV3',{'function debugV3(action,varargin)','global V331MOCK','if strcmp(action,''meta''),V331MOCK.notes{end+1}=varargin{1};end','end'});
stub(root,'EyelinkDoTrackerSetup',{'function EyelinkDoTrackerSetup(varargin)','global V331MOCK','V331MOCK.setup=V331MOCK.setup+1;','end'});
cd(root);
clear runBlockDriftCorrection Eyelink KbCheck KbName Screen WaitSecs DrawFormattedText debugV3 EyelinkDoTrackerSetup
names={'runBlockDriftCorrection','Eyelink','KbCheck','KbName','Screen','WaitSecs','DrawFormattedText','debugV3','EyelinkDoTrackerSetup'};
for k=1:numel(names), assert(strcmpi(which(names{k}),fullfile(root,[names{k} '.m'])),'Mock path mismatch; do not run'); end
% Skip at prompt: absolutely no device calls.
V331MOCK=state([1 1 0],0,false,false);
assert(~runOne()); assert(isempty(V331MOCK.ops)&&V331MOCK.setup==0&&isempty(V331MOCK.keys));
% Successful drift; normal start/end messages, one synchronous call.
V331MOCK=state([2 0 0],0,false,false);
assert(~runOne()); assert(isequal(V331MOCK.ops,{'Message','DriftCorrStart','Message'}));
% Escape/terminate: no follow-up calls, no auto-setup, release before return.
for rc=[27 32767]
    V331MOCK=state([2 0 1 0],rc,false,false);
    assert(~runOne()); assert(isequal(V331MOCK.ops,{'Message','DriftCorrStart'})&&V331MOCK.setup==0&&isempty(V331MOCK.keys));
    assert(any(cellfun(@(s)~isempty(strfind(s,'NOT_ACCEPTED')),V331MOCK.notes)));
end
% Unexpected return and MATLAB exception: explicit local Escape, no SDK cleanup.
for fail=[false true]
    V331MOCK=state([2 0 0 1 0],-1,fail,false);
    assert(~runOne()); assert(isequal(V331MOCK.ops,{'Message','DriftCorrStart'})&&V331MOCK.setup==0&&isempty(V331MOCK.keys));
end
% V3.3 reported exception when writing DRIFT_CORR_END.
V331MOCK=state([2 0 0],0,false,true);
assert(~runOne()); assert(any(cellfun(@(s)~isempty(strfind(s,'DRIFT_MESSAGE_ERROR')),V331MOCK.notes)));
% P remains explicit calibration; skip from redrawn prompt.
V331MOCK=state([3 0 0 1 0],0,false,false);
assert(~runOne()); assert(V331MOCK.setup==1&&isempty(V331MOCK.ops));
fprintf('V3.3.1 drift Escape mock tests PASS.\n');
end

function aborted=runOne()
aborted=runBlockDriftCorrection(1,[0 0 1920 1080],[0 0 0],45,struct(),3,'test','TEST');
end
function s=state(keys,status,driftError,endError)
s=struct('keys',keys,'status',status,'driftError',driftError,'endError',endError, ...
    'setup',0,'ops',{{}},'messages',{{}},'notes',{{}});
end
function stub(root,name,lines)
f=fopen(fullfile(root,[name '.m']),'w'); assert(f>0);
guard=onCleanup(@()fclose(f)); %#ok<NASGU>
for i=1:numel(lines), fprintf(f,'%s\n',lines{i}); end
end
function restoreTest(original,root)
clear runBlockDriftCorrection Eyelink KbCheck KbName Screen WaitSecs DrawFormattedText debugV3 EyelinkDoTrackerSetup
cd(original);
clear global V331MOCK
if exist(root,'dir'), rmdir(root,'s'); end
end
