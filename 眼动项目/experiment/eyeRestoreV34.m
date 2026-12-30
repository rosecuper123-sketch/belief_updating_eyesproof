function ok = eyeRestoreV34()
% LOCAL operator confirmation only. Never query or reset an abnormal tracker.
% Operator must first verify original Host EDF is open, tracker idle and valid
% calibration is still available. The next trial must StartRecording + gaze gate.
ok=eyeV34('opened') && eyeV34('calibrated') && ~strcmp(eyeV34('mode'),'behavior');
if ok, eyeV34('restore'); end
end
