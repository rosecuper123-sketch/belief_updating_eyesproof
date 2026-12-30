function journalV34(plan,tid,b,i,row,log,mouse,stage,score)
% Stage journal and immutable trial identity. Stage 'iti_done' is behavior complete
% but recording closure is not yet verified. 'complete' verifies the software calls.
rec=struct('trial',tid,'block',b,'index',i,'row',row,'log',log,'mouse',mouse, ...
    'stage',stage,'score',score,'eye_status',eyeV34('status'));
base=sprintf('trial_T%03d',tid);
pending=fullfile(plan.root,[base '_' stage '.mat']);
done=fullfile(plan.root,[base '.mat']);
if strcmp(stage,'complete')
    assert(~exist(done,'file'),'Refusing to overwrite completed trial journal');
    atomicV34(done,struct('rec',rec));
    atomicV34(fullfile(plan.root,'checkpoint.mat'),struct('last_completed_trial',tid, ...
        'next_trial',tid+1,'block',b,'score',score,'eye_status',rec.eye_status));
else
    assert(~exist(pending,'file'),'Refusing to overwrite immutable stage journal');
    atomicV34(pending,struct('rec',rec));
end
end
