function atomicV34(dest,payload)
% Write a complete MAT to a sibling temporary file, then publish it.
% A disk error is intentionally fatal: never advance with unprotected behavior.
parent=fileparts(dest);
tmp=[tempname(parent) '.mat'];
save(tmp,'-struct','payload','-v7');
[ok,msg]=movefile(tmp,dest,'f');
if ~ok, error('V34:SaveFailed','Cannot publish %s: %s',dest,msg); end
end
