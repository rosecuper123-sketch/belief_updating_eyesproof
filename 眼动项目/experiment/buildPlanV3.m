function plan = buildPlanV3(folder, subject, seeds)
% Local, single acquisition station. Explicit seeds only for offline replay.
plan.version = 3;
plan.subject = subject;
plan.counts = [10 40 10 80];
plan.starts = cumsum([1 plan.counts(1:3)]);
plan.generator = 'mrg32k3a';
plan.matlab = version;
plan.baseline = .6;
plan.feedback = 2;
plan.hold = .4;
plan.pause = 30;
plan.iti = zeros(1,140);
plan.expect = nan(1,140);
plan.win = nan(1,140);
plan.rejected = [];
used = [];
existing = {};
if nargin < 3
    if ~exist(folder,'dir'), mkdir(folder); end
    path = fullfile(folder,sprintf('S%02d_plan.mat',subject));
    assert(~exist(path,'file'),'Subject already registered. Do not replay exposed trials.');
    files = dir(fullfile(folder,'S*_plan.mat'));
    for k = 1:numel(files)
        old = load(fullfile(folder,files(k).name),'plan');
        existing{end+1} = old.plan.win;
        used = [used old.plan.outcomeSeed old.plan.timingSeed old.plan.rejected];
    end
    seeds = [fresh(used) fresh(used)];
    while seeds(1)==seeds(2), seeds(2)=fresh(used); end
end
assert(numel(seeds)==2 && seeds(1)~=seeds(2));
plan.timingSeed = seeds(2);
t = RandStream(plan.generator,'Seed',seeds(2));
for b=1:4
    t.Substream=b;
    idx=plan.starts(b)+(0:plan.counts(b)-1);
    plan.iti(idx)=1+.5*rand(t,1,numel(idx));
    if mod(b,2)==0, plan.expect(idx)=.8+.4*rand(t,1,numel(idx)); end
end
for attempt=1:100
    plan.outcomeSeed=seeds(1);
    s=RandStream(plan.generator,'Seed',seeds(1));
    duplicate=false;
    quota=[14 12];
    for r=1:2
        s.Substream=r;
        idx=plan.starts(2*r)+(0:plan.counts(2*r)-1);
        for j=1:20:numel(idx)
            plan.win(idx(j:j+19))=randperm(s,20)<=quota(r);
        end
        for k=1:numel(existing)
            duplicate=duplicate || isequal(existing{k}(idx),plan.win(idx));
        end
    end
    if ~duplicate, break; end
    plan.rejected(end+1)=seeds(1);
    seeds(1)=fresh([used plan.rejected seeds(2)]);
end
assert(~duplicate,'Duplicate feedback plan');
if nargin<3
    tmp=[tempname(folder) '.mat'];
    save(tmp,'plan');
    assert(movefile(tmp,path),'Cannot register plan');
end
end

function seed=fresh(used)
while true
    id=char(javaMethod('randomUUID','java.util.UUID'));
    seed=hex2dec(id(1:8));
    if ~ismember(seed,used), return; end
end
end
