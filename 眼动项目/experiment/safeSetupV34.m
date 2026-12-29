function safeSetupV34(window,el)
if strcmp(eyeV34('mode'),'behavior'), return; end
if strcmp(eyeV34('mode'),'eye') && hostSetupV34(window,el), return; end
eyeV34('fault','Setup failed or explicitly interrupted');
eyeRecoveryV34(window,el,'Setup not accepted');
end
