function safeSetupV34(window,el)
if strcmp(eyeV34('mode'),'behavior'), return; end
% Prompt BEFORE entering blocking vendor setup, including at block start.
% Full setup is required here: F8 cannot reuse the previous block calibration.
eyeV34('calibrated',false);
eyeRecoveryV34(window,el,'Full calibration/validation required: verify Host, Ctrl+F9 to start');
end
