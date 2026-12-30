function ok=legacySetupV34(window,el)
% Standard PTB setup, same vendor entry point as the tested V3.3.
% No native preflight/cleanup calls on a fault; operator checks Host first.
ok=false;
if ~eyeV34('opened') || strcmp(eyeV34('mode'),'behavior'), return; end
eyeV34('calibrated',false);
eyeV34('note','NATIVE_BEGIN EyelinkDoTrackerSetup');
try
    EyelinkDoTrackerSetup(el);
    eyeV34('note','NATIVE_END EyelinkDoTrackerSetup');
catch ME
    eyeV34('fault',['Legacy setup: ' ME.message]); return;
end
% Vendor setup has returned; only now can MATLAB poll these keys.
k=confirmEyeV341(window,'Host calibration AND validation accepted');
if k==8
    eyeV34('calibrated',true);
    ok=eyeRestoreV34();
    if ok, eyeV34('note','LEGACY_SETUP_ACCEPTED operator'); end
elseif k==10
    eyeBehaviorV34(); ok=true;
elseif k==12
    error('Experiment:UserAbort','Setup safe stop');
else
    eyeV34('fault','Setup not accepted by operator');
end
end
