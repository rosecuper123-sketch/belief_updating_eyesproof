function test_v34_faults()
% MATLAB fault-injection unit test. No real EyeLink connection; does not run stimuli.
% Run from experiment on Display PC before the hardware acceptance tests.
root=tempname; mkdir(root);
guard=onCleanup(@()rmdir(root,'s')); %#ok<NASGU>
failOp=''; failText=''; failMode=''; callCount=0;
eyeV34('init',root,@mockEye);
eyeV34('opened',true); eyeV34('calibrated',true);
eyeV34('trial',1,1);
failOp='Message'; failText='DRIFT_CORR_END'; failMode='throw';
assert(eyeV34('call','Message','BLOCK4_MID_RESPONSE_DRIFT_CORR_END')==-1);
assert(strcmp(eyeV34('mode'),'eye')); % exact user error is noncritical
assert(strcmp(eyeV34('status'),'eye_ok'));
failText='STIMULUS_ONSET';
assert(eyeV34('call','Message','STIMULUS_ONSET')==-1);
assert(strcmp(eyeV34('status'),'eye_invalid'));
old=callCount;
eyeV34('call','Message','OUTCOME 1'); assert(callCount==old);
failOp=''; assert(eyeRestoreV34()); eyeV34('trial',2,1);
assert(strcmp(eyeV34('status'),'eye_ok'));
failOp='NewFloatSampleAvailable'; failMode='status'; failText='';
assert(eyeV34('call','NewFloatSampleAvailable')==-1);
assert(strcmp(eyeV34('mode'),'eye')); % no sample is not by itself disconnection
failOp='StartRecording'; assert(eyeV34('call','StartRecording')==-1);
assert(strcmp(eyeV34('mode'),'pending'));
failOp='IsConnected'; assert(~eyeRestoreV34());
eyeV34('behavior'); old=callCount;
assert(eyeV34('call','StartRecording')==-1 && callCount==old);
eyeV34('trial',3,1); assert(strcmp(eyeV34('status'),'behavior_only'));
failOp=''; assert(eyeRestoreV34()); eyeV34('trial',4,1);
% Simulate first trial reaching ITI end and StopRecording failure.
plan=struct('root',root,'counts',[1 1 1 1]); save(fullfile(root,'plan.mat'),'plan');
eyeV34('trial',1,1);
m=struct('trial',1,'samples',[0 0 0 0 0;.5 10 10 1 1]);
l=struct('id',1,'attempt',1); row=[1 .5];
journalV34(plan,1,1,1,row,l,m,'choice',NaN);
journalV34(plan,1,1,1,row,l,m,'iti_done',NaN);
x=recoverV34(root); assert(isempty(x.completed_ids)&&isequal(x.behavior_complete_ids,1));
failOp='StopRecording'; failMode='throw';
assert(eyeV34('call','StopRecording')==-1 && strcmp(eyeV34('status'),'eye_invalid'));
journalV34(plan,1,1,1,row,l,m,'complete',NaN);
x=recoverV34(root); assert(isequal(x.completed_ids,1) && strcmp(x.completed{1}.eye_status,'eye_invalid'));
assert(~x.automatic_resume_allowed);
fprintf('V3.4 MATLAB unit fault tests PASS (mock only).\n');
    function out=mockEye(op,varargin)
        callCount=callCount+1;
        hit=strcmpi(op,failOp);
        if ~isempty(failText)
            hit=hit && ~isempty(varargin) && ~isempty(strfind(varargin{1},failText)); %#ok<STREMP>
        end
        if hit
            if strcmp(failMode,'throw'), error('Mock:Hardware','Injected EyeLink exception'); end
            out=-1; return;
        end
        if strcmpi(op,'IsConnected'), out=1; else, out=0; end
    end
end
