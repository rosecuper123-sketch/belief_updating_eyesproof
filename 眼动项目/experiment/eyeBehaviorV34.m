function eyeBehaviorV34()
% Explicit degradation; preserve original open EDF for transfer.
if eyeV34('opened') && eyeV34('raw','IsConnected')>0
    eyeV34('raw','StopRecording'); eyeV34('raw','Command','set_idle_mode');
end
eyeV34('behavior');
end
