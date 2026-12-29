function waitReleaseV34()
% Bound release wait; no KbWait blocking on a held key.
t=GetSecs;
while KbCheck && GetSecs-t<2, WaitSecs(.02); end
end
