function out = debugV3(action,varargin)
% Formal and debug sessions share logging, only debug enables screenshots.
persistent cfg seen
if isempty(cfg), cfg=struct('active',false); end
out=[];
switch action
    case 'active'
        out=cfg.active;
    case 'get'
        out=cfg;
    case 'formal'
        cfg=varargin{1};
        addlog(cfg,'V3.4 FORMAL_START');
    case 'init'
        assert(~cfg.active,'Another debug session is still active');
        parent=fullfile(fileparts(mfilename('fullpath')),'v3_debug_local');
        if ~exist(parent,'dir'), mkdir(parent); end
        uuid=char(javaMethod('randomUUID','java.util.UUID'));
        session=fullfile(parent,[datestr(now,'yyyymmdd_HHMMSS') '_' uuid(1:8)]);
        assert(~exist(session,'dir'),'Session collision');
        mkdir(session); mkdir(fullfile(session,'screenshots'));
        other=char(javaMethod('randomUUID','java.util.UUID'));
        seeds=[hex2dec(uuid(1:8)) hex2dec(other(1:8))];
        while seeds(1)==seeds(2)
            other=char(javaMethod('randomUUID','java.util.UUID'));
            seeds(2)=hex2dec(other(1:8));
        end
        cfg=struct('active',true,'session',session,'profile',varargin{1}, ...
            'sizeMode',varargin{2},'edfName',['D' upper(uuid(1:7)) '.edf'], ...
            'seeds',seeds,'fontName',varargin{3});
        seen={};
        out=cfg;
        save(fullfile(session,'debug_config.mat'),'cfg');
        addlog(cfg,sprintf('profile=%s size=%s edf=%s seeds=%.0f,%.0f',cfg.profile,cfg.sizeMode,cfg.edfName,seeds));
    case 'plan'
        plan=varargin{1};
        if strcmp(cfg.sizeMode,'quick')
            % Keep complete, original 20-trial outcome groups.
            idx=[1:2 11:30 51:52 61:80];
            plan.counts=[2 20 2 20];
            plan.starts=cumsum([1 plan.counts(1:3)]);
            plan.win=plan.win(idx); plan.iti=plan.iti(idx); plan.expect=plan.expect(idx);
        else
            idx=1:sum(plan.counts);
        end
        plan.debug=true; plan.debugProfile=cfg.profile;
        plan.debugSize=cfg.sizeMode; plan.sourceTrial=idx;
        out=plan;
    case 'command'
        if ~isfield(cfg,'session'), return; end
        cmd=varargin{1};
        eyeV34('note',['NATIVE_BEGIN Command ' cmd]);
        status=Eyelink('Command',cmd);
        eyeV34('note',['NATIVE_END Command ' cmd]);
        addlog(cfg,sprintf('EyeLink command status=%d: %s',status,cmd));
        if status~=0, warning('EyeLink command rejected: %s (%d)',cmd,status); end
    case 'meta'
        if isfield(cfg,'session'), addlog(cfg,varargin{1}); end
    case 'capture'
        if ~cfg.active || ~strcmp(cfg.profile,'screens'), return; end
        window=varargin{1}; name=varargin{2};
        if any(strcmp(seen,name)), return; end
        seen{end+1}=name; % don't retry indefinitely in a frame loop
        start=GetSecs;
        try
            image=Screen('GetImage',window,[],'frontBuffer');
            path=fullfile(cfg.session,'screenshots',sprintf('%03d_%s.png',numel(seen),name));
            imwrite(image,path);
            addlog(cfg,sprintf('SCREEN_OK %s duration_ms=%.2f',name,1000*(GetSecs-start)));
        catch ME
            addlog(cfg,sprintf('SCREEN_FAILED %s: %s',name,ME.message));
            warning('Debug screenshot failed: %s',ME.message);
        end
    case 'finish'
        if isfield(cfg,'session'), addlog(cfg,'SESSION_CLOSED'); end
        cfg=struct('active',false); seen={};
end
end
function addlog(cfg,msg)
fid=fopen(fullfile(cfg.session,'diagnostic.log'),'a');
if fid<0, warning('Cannot write diagnostic.log'); return; end
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s | %s\n',datestr(now,'yyyy-mm-dd HH:MM:SS.FFF'),msg);
end
