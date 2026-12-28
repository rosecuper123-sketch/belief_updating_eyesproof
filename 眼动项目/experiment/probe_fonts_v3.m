function folder=probe_fonts_v3()
% Run separately, before connecting to EyeLink. Space advances, ESC ends.
folder=fullfile(fileparts(mfilename('fullpath')),'v3_debug_local',['fonts_' datestr(now,'yyyymmdd_HHMMSSFFF')]);
mkdir(folder);
guard=onCleanup(@()sca); %#ok<NASGU>
KbName('UnifyKeyNames');
[w,r]=PsychImaging('OpenWindow',0,[128 128 128]);
names={'SimSun','Microsoft YaHei','SimHei'};
fid=fopen(fullfile(folder,'fonts.txt'),'w');
assert(fid>=0); closeLog=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'MATLAB %s, PTB %s, renderer %g, display %dx%d\n',version,PsychtoolboxVersion,Screen('Preference','TextRenderer'),r(3),r(4));
for i=1:numel(names)
    try
        Screen('TextFont',w,names{i});
        Screen('FillRect',w,[128 128 128]);
        Screen('TextSize',w,24);
        DrawFormattedText(w,double([names{i} '   SPACE: next    ESC: end']),'center',round(.06*r(4)),[0 0 0]);
        sizes=[22 35 45 55];
        for j=1:4
            Screen('TextSize',w,sizes(j));
            Screen('TextStyle',w,double(j==4));
            str=double('请保持注视  中奖概率  投币  70%');
            y=round((.18+.19*(j-1))*r(4));
            DrawFormattedText(w,str,'center',y,[0 0 0]);
        end
        Screen('TextStyle',w,0);
        Screen('Flip',w);
        fprintf(fid,'%s -> %s, renderer %g\n',names{i},Screen('TextFont',w),Screen('Preference','TextRenderer'));
        imwrite(Screen('GetImage',w,[],'frontBuffer'),fullfile(folder,[names{i} '.png']));
        KbReleaseWait;
        [~,keys]=KbWait;
        if keys(KbName('ESCAPE')), break; end
    catch ME
        fprintf(fid,'%s error %s\n',names{i},ME.message);
    end
end
fprintf('Font samples: %s\n',folder);
end
