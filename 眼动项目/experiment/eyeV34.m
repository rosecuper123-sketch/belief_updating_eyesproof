function out = eyeV34(action,varargin)
% EyeLink fault containment. Never pretend that a failed eye call succeeded.
% Test adapter may be injected ONLY by tests (production supplies @Eyelink).
persistent s
out=[];
if strcmp(action,'init')
    s=struct('root',varargin{1},'mode','eye','opened',false,'trial',0,'attempt',0, ...
        'bad',false,'startedInEye',false,'calibrated',false,'why','','backend',@Eyelink);
    if numel(varargin)>1, s.backend=varargin{2}; end
    return;
end
if isempty(s), error('EyeV34:Uninitialized','Call eyeV34 init first'); end
switch action
    case 'mode'
        out=s.mode;
    case 'opened'
        if ~isempty(varargin), s.opened=logical(varargin{1}); end
        out=s.opened;
    case 'calibrated'
        if ~isempty(varargin), s.calibrated=logical(varargin{1}); end
        out=s.calibrated;
    case 'trial'
        s.trial=varargin{1}; s.attempt=varargin{2};
        s.startedInEye=strcmp(s.mode,'eye'); s.bad=~s.startedInEye; s.why='';
    case 'status'
        if strcmp(s.mode,'behavior') && ~s.startedInEye, out='behavior_only';
        elseif s.bad || strcmp(s.mode,'pending'), out='eye_invalid';
        else, out='eye_ok'; end
    case 'fault'
        s.bad=true; s.why=varargin{1}; if ~strcmp(s.mode,'behavior'), s.mode='pending'; end
        logline(s,'FAULT',s.why);
    case 'note'
        logline(s,'NOTE',varargin{1});
    case 'behavior'
        s.mode='behavior'; s.bad=true;
        logline(s,'MODE','behavior_only (operator choice)');
    case 'restore'
        % Only caller may restore after confirming original file/link and idle state.
        if strcmp(s.mode,'behavior') || ~s.opened || ~s.calibrated, return; end
        s.mode='eye'; logline(s,'MODE','operator verified Host; next trial requires recording + gaze gate');
    case {'call','raw'}
        op=varargin{1}; args=varargin(2:end);
        % Never touch a pending/abandoned tracker, even through 'raw'.
        if ~strcmp(s.mode,'eye'), out=-1; return; end
        % Keep per-frame sample polling free of disk I/O. Trace the gate as
        % a whole, but record every other native call BEFORE entering it.
        trace=~any(strcmpi(op,{'EyeAvailable','NewFloatSampleAvailable','NewestFloatSample','CheckRecording'}));
        label=op;
        if any(strcmpi(op,{'Message','Command'})) && ~isempty(args)
            label=[op ' ' char(args{1})];
        end
        if trace, logline(s,'NATIVE_BEGIN',label); end
        optional=strcmpi(op,'Command') || (strcmpi(op,'Message') && ~isempty(args) && ...
            ~isempty(regexp(char(args{1}),'^(BREAK_|DISPLAY_COORDS|.*DRIFT_CORR_)','once')));
        % Query, command or sample; StopRecording/SetOfflineMode/Shutdown may not return output.
        try
            if any(strcmpi(op,{'StopRecording','SetOfflineMode','Shutdown'}))
                feval(s.backend,op,args{:}); out=0;
            else
                out=feval(s.backend,op,args{:});
            end
            failed=false;
            if any(strcmpi(op,{'Message','Command','StartRecording','CheckRecording','OpenFile','CloseFile','WaitForModeReady','DriftCorrStart','ApplyDriftCorr','StartSetup'}))
                failed=~isnumeric(out)||~isscalar(out)||out~=0;
            elseif any(strcmpi(op,{'IsConnected'}))
                failed=~isnumeric(out)||~isscalar(out)||out<0;
                if strcmpi(op,'IsConnected'), failed=failed||out==0; end
            end
            if trace, logline(s,'NATIVE_END',label); end
            if failed
                if isnumeric(out)&&isscalar(out), msg=sprintf('%s status=%g',op,out); else, msg=[op ' invalid status']; end
                if ~optional, s.bad=true; s.mode='pending'; s.why=msg; end
                logline(s,'CALL_ERROR',msg);
            end
        catch ME
            out=-1; msg=[op ': ' ME.message];
            % Drift/break marker exceptions are nonfatal but quarantine link.
            s.bad=true; s.mode='pending'; s.why=msg;
            logline(s,'CALL_EXCEPTION',msg);
        end
        % Optional message failure may be a link fault. Detect it at next trial start,
        % but do not lose the current behavior for a cosmetic message failure.
    otherwise
        error('EyeV34:BadAction','Unknown action %s',action);
end
end

function logline(s,kind,msg)
% Nonfatal diagnostics cannot mask original failure; trial journal is required.
try
    fid=fopen(fullfile(s.root,'eye_faults.tsv'),'a');
    if fid<0, return; end
    c=onCleanup(@()fclose(fid)); %#ok<NASGU>
    msg=regexprep(char(msg),'[\r\n\t]+',' ');
    fprintf(fid,'%s\t%d\t%d\t%s\t%s\n',datestr(now,'yyyy-mm-dd HH:MM:SS.FFF'),s.trial,s.attempt,kind,msg);
catch
    % Do not mask an EyeLink failure by a secondary logging failure.
end
end
