"""Static source contracts; NOT an execution of MATLAB or Psychtoolbox."""
from pathlib import Path
base=Path(__file__).resolve().parent
def read(name): return (base/name).read_text()
def main():
    for name in ['eyeBehaviorV34.m','eyeRestoreV34.m','confirmEyeV341.m','eyeRecoveryV34.m']:
        s=read(name)
        assert "eyeV34('raw'" not in s and "eyeV34('call'" not in s and "Eyelink('" not in s
    assert "EyelinkDoTrackerSetup(el);" in read('legacySetupV34.m')
    assert "EyelinkDoDriftCorrection(el,round(Rect(3)/2),round(Rect(4)/2),1,0);" in read('runBlockDriftCorrection.m')
    for name in ['legacySetupV34.m','hostSetupV34.m','safeSetupV34.m','runBlockDriftCorrection.m']:
        s=read(name)
        for op in ['StartSetup','DriftCorrStart','WaitForModeReady','ApplyDriftCorr','CalResult']:
            assert f"'{op}'" not in s
    e=read('eyeV34.m')
    assert e.index("if ~strcmp(s.mode,'eye'), out=-1; return; end")<e.index('feval(s.backend')
    assert "strcmp(s.mode,'behavior') || ~s.opened || ~s.calibrated" in e
    for name in ['response.m','noresponse.m']:
        s=read(name)
        assert s.index("'choice',") < s.index("'RESPONSE_MADE'")
        assert s.index("'iti_done',") < s.index("'ITI_OFFSET'")
        assert s.index("'iti_done',") < s.rindex("'StopRecording'")
        assert s.index("'complete',") < s.index("atomicV34(dest")
        assert "eyeBehaviorV34();" in s
    s=read('response.m')
    assert s.index("'feedback',") < s.index("FB_ONSET_SCORE")
    e=read('experiment1_A.m')
    assert e.index("atomicV34(fullfile(root,'behavior.mat')")<e.index('transferSuccess=finishEyeV34')
    abort=e[e.index('catch ME\n    % FIRST salvage'):e.index('%% 估计板块的函数')]
    assert 'finishEyeV34(' not in abort and 'Eyelink(' not in abort and "eyeV34('raw'" not in abort
    assert "if behaviorOnlyStart || plan.simulated" in e
    f=read('finishEyeV34.m')
    assert f.index("~strcmp(eyeV34('mode'),'eye')")<f.index("eyeV34('call','IsConnected')")
    j=read('journalV34.m')
    assert "[base '_' stage '.mat']" in j and 'delete(' not in j
    print('V3.4.1 static contracts PASS (not runtime testing).')
if __name__=='__main__': main()
