function ok = eyeRestoreV34()
% Reuse the original open EDF only. Never create/reopen an EDF on reconnect.
ok=false;
if ~eyeV34('opened') || eyeV34('raw','IsConnected')<=0, return; end
eyeV34('raw','StopRecording');
if eyeV34('raw','Command','set_idle_mode')~=0, return; end
if eyeV34('raw','WaitForModeReady',500)~=0, return; end
if eyeV34('raw','IsConnected')<=0, return; end
eyeV34('restore'); ok=true;
end
