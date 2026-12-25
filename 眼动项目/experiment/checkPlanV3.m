function checkPlanV3()
a=buildPlanV3('',1,[1024 2026]);
b=buildPlanV3('',1,[1024 2027]);
c=buildPlanV3('',1,[1025 2026]);
assert(isequaln(a.win,b.win) && ~isequal(a.iti,b.iti));
assert(~isequaln(a.win,c.win) && isequaln(a.expect,c.expect));
assert(isequal(a.starts,[1 11 51 61]));
assert(isequal(sum(reshape(a.win(isfinite(a.win)),20,[])),[14 14 12 12 12 12]));
assert(all(a.iti>=1 & a.iti<=1.5));
assert(isequaln(a,buildPlanV3('',1,[1024 2026])));
end
