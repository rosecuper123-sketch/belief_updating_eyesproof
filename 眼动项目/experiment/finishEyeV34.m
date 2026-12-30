function success=finishEyeV34(folder,edfFile)
% Normal completion ONLY, after behavior is stored. Never probe a faulted
% or abandoned tracker. On failure stop issuing SDK calls; manual Host export.
success=false;
if ~eyeV34('opened') || ~strcmp(eyeV34('mode'),'eye')
    eyeV34('note',['EDF_MANUAL_EXPORT_REQUIRED ' edfFile]); return;
end
if ~exist(folder,'dir'), mkdir(folder); end
dest=fullfile(folder,edfFile);
if exist(dest,'file')
    eyeV34('note','EDF destination exists: left intact; verify manually'); return;
end
% All finalization is downstream of the behavior commit. No retries.
if eyeV34('call','IsConnected')<=0, return; end
if eyeV34('call','StopRecording')~=0, return; end
eyeV34('note','NATIVE_BEGIN SetOfflineMode');
if eyeV34('call','SetOfflineMode')~=0, return; end
eyeV34('note','NATIVE_END SetOfflineMode');
WaitSecs(.05);
eyeV34('note','NATIVE_BEGIN CloseFile');
try
    Eyelink('CloseFile'); % same no-output interface as V3.3/V3.4
    eyeV34('note','NATIVE_END CloseFile');
catch ME
    eyeV34('fault',['EDF close failed: ' ME.message]); return;
end
WaitSecs(2);
tmp=[tempname(folder) '.edf'];
status=eyeV34('call','ReceiveFile',edfFile,tmp,0);
if isnumeric(status)&&isscalar(status)&&status>0&&exist(tmp,'file')
    d=dir(tmp);
    if d.bytes==status
        [ok,msg]=movefile(tmp,dest);
        if ok, success=true; else, eyeV34('note',['EDF publish failed: ' msg]); end
    end
end
if ~success
    eyeV34('note',['EDF_MANUAL_EXPORT_REQUIRED ' edfFile]); return;
end
eyeV34('note',['EDF_TRANSFER_VERIFIED_BYTES ' edfFile]);
eyeV34('call','Shutdown');
end
