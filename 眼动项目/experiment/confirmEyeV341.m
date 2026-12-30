function k=confirmEyeV341(window,what)
% Pure Display-side prompt. No SDK calls or implicit timeout acceptance.
Screen('FillRect',window,[128 128 128]);
old=Screen('TextSize',window);
guard=onCleanup(@()Screen('TextSize',window,old)); %#ok<NASGU>
Screen('TextSize',window,32);
DrawFormattedText(window,double('请等待主试确认眼动设备。'),'center','center',[0 0 0]);
Screen('Flip',window);
fprintf('%s? Verify Host idle + original EDF open. Ctrl+F8 accept, F9 redo, F10 behavior-only, F12 stop (all with Ctrl).\n',what);
waitReleaseV34;
while true
    k=eyeHotkeyV34();
    if ismember(k,[8 9 10 12]), waitReleaseV34; return; end
    WaitSecs(.02);
end
end
