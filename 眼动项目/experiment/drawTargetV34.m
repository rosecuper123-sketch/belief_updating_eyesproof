function drawTargetV34(window,x,y,el)
% Draw target matching the existing el percent-of-width setting.
r=Screen('Rect',window); d=max(4,round((r(3)-r(1))*el.calibrationtargetsize/100));
inner=max(2,round((r(3)-r(1))*el.calibrationtargetwidth/100));
Screen('FillOval',window,el.foregroundcolour,[x-d/2 y-d/2 x+d/2 y+d/2]);
Screen('FillOval',window,el.backgroundcolour,[x-inner/2 y-inner/2 x+inner/2 y+inner/2]);
end
