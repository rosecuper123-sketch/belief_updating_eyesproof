function summary = recoverV34(root)
% Offline salvage. Never fabricate trials, never overwrite behavior.mat.
% A pending iti_done includes behavior & mouse but unknown eye closure.
p=load(fullfile(root,'plan.mat'),'plan'); plan=p.plan;
summary=struct('plan',plan,'completed',{{}},'pending',{{}},'completed_ids',[], ...
    'behavior_complete_ids',[],'uncertain_feedback_ids',[]);
if exist(fullfile(root,'estimation_partial.mat'),'file')
    e=load(fullfile(root,'estimation_partial.mat')); summary.estimation=e.estimation;
end
for tid=1:sum(plan.counts)
    done=fullfile(root,sprintf('trial_T%03d.mat',tid));
    pending=fullfile(root,sprintf('trial_T%03d_pending.mat',tid)); % V3.4 legacy
    % New immutable stages. Prefer latest stage when final commit is absent.
    stages={'iti_done','feedback','choice'};
    for st=1:numel(stages)
        candidate=fullfile(root,sprintf('trial_T%03d_%s.mat',tid,stages{st}));
        if exist(candidate,'file'), pending=candidate; break; end
    end
    if exist(done,'file')
        x=load(done,'rec'); assert(x.rec.trial==tid && strcmp(x.rec.stage,'complete'));
        summary.completed{end+1}=x.rec; summary.completed_ids(end+1)=tid;
        summary.behavior_complete_ids(end+1)=tid;
    elseif exist(pending,'file')
        x=load(pending,'rec'); assert(x.rec.trial==tid);
        summary.pending{end+1}=x.rec;
        if strcmp(x.rec.stage,'iti_done')
            summary.behavior_complete_ids(end+1)=tid;
        elseif mod(x.rec.block,2)==0
            % A crash near Flip can expose feedback before the next write.
            summary.uncertain_feedback_ids(end+1)=tid;
        end
    end
end
m=setdiff(1:sum(plan.counts),summary.completed_ids);
if isempty(m), summary.next_expected_trial=sum(plan.counts)+1; else, summary.next_expected_trial=m(1); end
summary.automatic_resume_allowed=false; % no silent replay of feedback or assumptions of uninterrupted learning
atomicV34(fullfile(root,'behavior_partial.mat'),summary);
end
