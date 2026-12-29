function key = eyeHotkeyV34(k)
% Cache key IDs so normal decision polling does not incur repeated lookup.
persistent ctrlIDs fIDs
if isempty(ctrlIDs)
    ctrlIDs=[]; names={'LeftControl','RightControl','LeftCtrl','RightCtrl'};
    for i=1:numel(names)
        try
            c=KbName(names{i}); ctrlIDs=[ctrlIDs c(:)']; %#ok<AGROW>
        catch
        end
    end
    ctrlIDs=unique(ctrlIDs(ctrlIDs>0)); fIDs=cell(1,6);
    for j=7:12, fIDs{j-6}=KbName(sprintf('F%d',j)); end
end
key=0;
if nargin==0, [down,~,k]=KbCheck; else, down=any(k); end
if ~down, return; end
c=ctrlIDs(ctrlIDs<=numel(k));
if isempty(c)||~any(k(c)), return; end
for j=7:12
    c=fIDs{j-6}; c=c(c>0 & c<=numel(k));
    if ~isempty(c)&&any(k(c)), key=j; return; end
end
end
