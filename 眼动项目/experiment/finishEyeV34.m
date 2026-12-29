function success=finishEyeV34(folder,edfFile)
% Called only AFTER behavior is stored. Do not overwrite an EDF already received.
success=false;
if ~eyeV34('opened'), return; end
if ~exist(folder,'dir'), mkdir(folder); end
dest=fullfile(folder,edfFile);
if exist(dest,'file')
    eyeV34('note','EDF destination exists: left intact; verify file manually');
    return;
end
if eyeV34('raw','IsConnected')<=0
    eyeV34('note','EDF on Host: connection unavailable, retrieve manually'); return;
end
eyeV34('raw','StopRecording');
% Some PTB versions have no output for CloseFile, so trap separately.
try
    Eyelink('Command','set_idle_mode'); WaitSecs(.05);
    Eyelink('CloseFile'); WaitSecs(2);
catch ME
    eyeV34('note',['EDF close failed: ' ME.message]); return;
end
% Transfer to a staging name; a failed partial transfer cannot replace the destination.
tmp=[tempname(folder) '.edf'];
for retry=1:3
    status=eyeV34('raw','ReceiveFile',edfFile,tmp,0);
    if isnumeric(status)&&isscalar(status)&&status>0&&exist(tmp,'file')
        d=dir(tmp);
        if d.bytes==status
            [ok,msg]=movefile(tmp,dest);
            if ok, success=true; break; end
            eyeV34('note',['EDF publish failed: ' msg]); break;
        end
    end
    % Preserve incomplete file for forensic inspection, use fresh staging name.
    tmp=[tempname(folder) '.edf']; WaitSecs(2);
end
if ~success, eyeV34('note','EDF transfer unverified; copy Host EDF manually'); end
eyeV34('raw','Shutdown');
end
