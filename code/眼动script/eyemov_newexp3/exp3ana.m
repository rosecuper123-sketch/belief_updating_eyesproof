em=Edf2Mat('recorddata\sub3_1.edf');

etime=em.RawEdf.FSAMPLE.time';
gx=em.RawEdf.FSAMPLE.gx(1,:)';
gy=em.RawEdf.FSAMPLE.gy(1,:)';

fevent=struct2table(em.RawEdf.FEVENT);

save pdata\sub3_1file.mat etime gx gy fevent