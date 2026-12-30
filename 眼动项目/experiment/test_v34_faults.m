function test_v34_faults()
% Execute on MATLAB Display PC. No real SDK or screens used.
root=tempname; mkdir(root);
guard=onCleanup(@()rmdir(root,'s')); %#ok<NASGU>
failOp=''; failText=''; failMode=''; callCount=0;
eyeV34('init',root,@mockEye);
eyeV34('opened',true); eyeV34('calibrated',true); eyeV34('trial',1,1);
failOp='Message'; failText='DRIFT_CORR_END'; failMode='throw';
assert(eyeV34('call','Message','BLOCK4_MID_RESPONSE_DRIFT_CORR_END')==-1);
assert(strcmp(eyeV34('mode'),'pending'));
old=callCount;
assert(eyeV34('call','StopRecording')==-1);
assert(eyeV34('raw','IsConnected')==-1 && callCount==old);
% F8 only changes local state, no SDK invocation. Invalid trial stays invalid.
assert(eyeRestoreV34() && callCount==old);
assert(strcmp(eyeV34('status'),'eye_invalid'));
eyeV34('trial',2,1); assert(strcmp(eyeV34('status'),'eye_ok'));
failOp='StartRecording'; failText=''; failMode='status';
assert(eyeV34('call','StartRecording')==-1 && strcmp(eyeV34('mode'),'pending'));
old=callCount;
eyeBehaviorV34();
assert(callCount==old && strcmp(eyeV34('status'),'eye_invalid'));
assert(~eyeRestoreV34() && callCount==old);
assert(eyeV34('raw','StopRecording')==-1 && callCount==old);
eyeV34('trial',3,1); assert(strcmp(eyeV34('status'),'behavior_only'));
assert(~finishEyeV34(root,'dummy.edf') && callCount==old);
% Fresh session, no prior accepted calibration: F8 cannot recover.
eyeV34('init',root,@mockEye);
eyeV34('opened',true); eyeV34('fault','failed calibration');
old=callCount; assert(~eyeRestoreV34() && callCount==old);
eyeV34('calibrated',true); assert(eyeRestoreV34() && callCount==old);
eyeV34('trial',1,1);
failOp='NewFloatSampleAvailable'; failMode='status';
assert(eyeV34('call','NewFloatSampleAvailable')==-1 && strcmp(eyeV34('mode'),'eye'));
% Immutable stages survive fault before final eye close.
plan=struct('root',root,'counts',[1 1 1 1]); save(fullfile(root,'plan.mat'),'plan');
m=struct('trial',1,'samples',[0 0 0 0 0;.5 10 10 1 1]);
l=struct('id',1,'attempt',1); row=[1 .5];
journalV34(plan,1,1,1,row,l,m,'choice',NaN);
journalV34(plan,1,1,1,row,l,m,'iti_done',NaN);
x=recoverV34(root); assert(isempty(x.completed_ids)&&isequal(x.behavior_complete_ids,1));
assert(exist(fullfile(root,'trial_T001_choice.mat'),'file')==2);
failOp='StopRecording'; failMode='throw';
assert(eyeV34('call','StopRecording')==-1 && strcmp(eyeV34('status'),'eye_invalid'));
journalV34(plan,1,1,1,row,l,m,'complete',NaN);
x=recoverV34(root); assert(isequal(x.completed_ids,1) && strcmp(x.completed{1}.eye_status,'eye_invalid'));
assert(~x.automatic_resume_allowed);
assert(exist(fullfile(root,'trial_T001_iti_done.mat'),'file')==2);
fprintf('V3.4.1 MATLAB mock fault tests PASS.\n');
    function out=mockEye(op,varargin)
        callCount=callCount+1;
        hit=strcmpi(op,failOp);
        if ~isempty(failText)
            hit=hit && ~isempty(varargin) && ~isempty(strfind(varargin{1},failText)); %#ok<STREMP>
        end
        if hit
            if strcmp(failMode,'throw'), error('Mock:Hardware','Injected SDK exception'); end
            out=-1; return;
        end
        if strcmpi(op,'IsConnected'), out=1; else, out=0; end
    end
end
