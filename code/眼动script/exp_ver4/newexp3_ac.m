clear
clc
sca
rng('Shuffle')

subID=input('Your ID:   ','s');
subAge=input('Your age:   ','s');
subhandness=input('Your handness:   ','s');
subgender=input('Your gender:   ','s');

try
    trialnum=720; %试次数

    %30个block 每个block24个试次
    cond=fullfact([3,4]); %3种条件,4种正确答案，每种情况60个试次
    %实验条件编号：1两种，2颜色，3形状

    cond=repmat(cond,60,1);
    cond=[cond,randi(6,trialnum,2)]; %颜色 形状
    %templateorder=randi(2,trialnum,1); %template呈现左右
    randomangle=randi(72,trialnum,1)-1; %0到71度随机旋转
    randomangle=repmat(randomangle,1,5);

    rt=zeros(trialnum,1);
    resp=zeros(trialnum,1);

    displaylist=cell(trialnum,6); %目标一定在第一列，第六列为呈现位置顺序
    for i=1:length(cond)
        switch cond(i,1)
            case 1 %redundant
                displaylist{i,1}=cond(i,2:4); %目标的方向、颜色、形状
                othercolor=shuffle(setdiff(1:6,cond(i,3)));
                othershape=shuffle(setdiff(1:6,cond(i,4)));

            case 2 %颜色对
                othershape=shuffle(setdiff(1:6,cond(i,4)));
                targetshape=othershape(end);
                displaylist{i,1}=[cond(i,2:3),targetshape];
                othercolor=shuffle(setdiff(1:6,cond(i,3)));

            case 3 %形状对
                othercolor=shuffle(setdiff(1:6,cond(i,3)));
                targetcolor=othercolor(end);
                displaylist{i,1}=[cond(i,2),targetcolor,cond(i,4)];
                othershape=shuffle(setdiff(1:6,cond(i,4)));
        end
        othercolor(end)=[];
        othershape(end)=[];
        otherori=randi(4,4,1); %四种方向随机
        otherall=[otherori,othercolor',othershape'];
        for j=1:4
            displaylist{i,j+1}=otherall(j,:);
        end

        displaylist{i,6}=randperm(5,5);
    end

    cond=num2cell(cond);
    alltrials=[cond,displaylist]; %条件、朝向、颜色、形状
    alltrials=shuffle(alltrials);

    %图形编号
    colorname={'Red','Orange','Yellow','Blue','Green','Purple'};
    shapename={'Square','Star','Triangle','Circle','Heart','Crescent'};
    oriname={'Up','Down','Left','Right'};

    lscreen=59.6;
    %wscreen=21.5;
    diseyescreen=70;
    HideCursor;
    Screen('Preference', 'SkipSyncTests', 0);
    %%%%%%%%%%%%%%%%%%%%%%%%
    window=Screen('OpenWindow',0,0);
    Screen('BlendFunction',window,GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA);
    [xcenter,ycenter]=WindowCenter(window);
    %%%%%%%%%%%%%%%%%%%%%%%%
    KbName('UnifyKeyNames');
    escape_key=KbName('escape');
    space_key=KbName('space');
    F_key=KbName('F');
    J_key=KbName('J');
    Q_key=KbName('Q');
    P_key=KbName('P');
    Up_key=KbName('UpArrow');
    Down_key=KbName('DownArrow');
    Left_key=KbName('LeftArrow');
    Right_key=KbName('RightArrow');

    degree2pixel=@(x) tand(x/2)*diseyescreen*2/(lscreen/2)*xcenter;
    Screen('TextSize', window, 100);
    lengthguide=degree2pixel(25);
    rectguide=[0 0 lengthguide lengthguide/28.6*16.11]; %指导语的框
    rectguide=CenterRectOnPoint(rectguide,xcenter,ycenter);

    restimage=Screen('MakeTexture',window,imread('newstimulus\rest.TIF'));
    endimage=Screen('MakeTexture',window,imread('newstimulus\end.TIF'));

    allstimulus=nan(6,6);
    for i=1:6 %6种颜色
        for j=1:6 %6种形状
            [img,~,alpha]=imread(['newstimulus\',colorname{i},shapename{j},'.png']);
            img(:,:,4)=alpha;
            allstimulus(i,j)=Screen('MakeTexture',window,img);
        end 
    end

    % colortemplate=nan(6);
    % for i=1:6
    %     [img,~,alpha]=imread(['newstimulus\Cue',colorname{i},'.png']);
    %     img(:,:,4)=alpha;
    %     colortemplate(i)=Screen('MakeTexture',window,img);
    % end
    % 
    % shapetemplate=nan(6);
    % for i=1:6
    %     [img,~,alpha]=imread(['newstimulus\Cue',shapename{i},'.png']);
    %     img(:,:,4)=alpha;
    %     shapetemplate(i)=Screen('MakeTexture',window,img);
    % end

    oriimage=nan(4);
    for i=1:4
        [img,~,alpha]=imread(['newstimulus\',oriname{i},'.png']);
        img(:,:,4)=alpha;
        oriimage(i)=Screen('MakeTexture',window,img);
    end
    
    [img,~,alpha]=imread('newstimulus\fixation.png');
    img(:,:,4)=alpha;
    fixation=Screen('MakeTexture',window,img);

    degree2pixel=@(x) tand(x/2)*diseyescreen*2/(lscreen/2)*xcenter;

    stimuluslength=degree2pixel(2.06); %搜索阵列刺激边长 模板边长
    stimulusrect=[0 0 stimuluslength stimuluslength];
    orilength=degree2pixel(0.5); %朝向刺激边长
    orirect=[0 0 orilength orilength];
    
    allorirect=zeros(6,2);
    allorirect(1,:)=[0 degree2pixel(0.01)]; %Square
    allorirect(2,:)=[0 degree2pixel(0.09)]; %Star
    allorirect(3,:)=[0 degree2pixel(0.25)]; %Triangle
    allorirect(4,:)=[degree2pixel(0.015),...
        degree2pixel(0.015)]; %Circle
    allorirect(5,:)=[degree2pixel(0.012) 0]; %Heart
    allorirect(6,:)=[degree2pixel(-0.53),...
        degree2pixel(0.06)]; %Crescent

    fixationlength=degree2pixel(0.61); %注视点边长
    fixationrect=CenterRectOnPoint([0 0 fixationlength fixationlength],xcenter,ycenter);
    awayfromcross=degree2pixel(3.08); %模板与注视点距离
    % templaterect{1}=CenterRectOnPoint([0 0 stimuluslength stimuluslength],xcenter-awayfromcross,ycenter); %左边模板位置
    % templaterect{2}=CenterRectOnPoint([0 0 stimuluslength stimuluslength],xcenter+awayfromcross,ycenter); %左边模板位置
    templaterect=CenterRectOnPoint([0 0 stimuluslength stimuluslength],xcenter,ycenter); %左边模板位置
    displayradius=degree2pixel(4.12); %搜索阵列虚拟圆半径
    theta=0:2*pi/5:8*pi/5; %未旋转前最右边的为1，逆时针
    theta=repmat(theta,trialnum,1);
    theta=theta+randomangle/180*pi;
    [xsearch,ysearch]=pol2cart(theta,displayradius);
    displayrect=cell(5,1);
    oridisplayrect=cell(5,1);

    fixeyelength=degree2pixel(2); %注视中央边界直径
    fixeyerect=CenterRectOnPoint([0 0 fixeyelength fixeyelength],xcenter,ycenter); %注视中央边界正方形

    %连接眼动仪
    dummymode=0;
    el=EyelinkInitDefaults(window);
    el.backgroundcolour = [0 0 0];
    el.calibrationtargetcolour = [255 255 255];
    EyelinkUpdateDefaults(el);

    if ~EyelinkInit(dummymode, 1)
        fprintf('Eyelink Init aborted.\n');
        cleanup;  % cleanup function
        return;
    end
    [v,vs] = Eyelink('GetTrackerVersion');
    fprintf('Running experiment on a ''%s'' tracker.\n', vs );

    Eyelink('command','link_sample_data = LEFT,RIGHT,GAZE,AREA');
    Eyelink('command','link_event_data = GAZE,GAZERES,HREF,AREA,VELOCITY');
    Eyelink('command','link_event_filter = LEFT,RIGHT,FIXATION,BLINK,SACCADE,BUTTON');
    Eyelink('command','saccade_velocity_threshold = 30');
    Eyelink('command','saccade_acceleration_threshold = 9500');

    filename=['sub',subID];
    edfname=[filename,'.edf'];

    Eyelink('Openfile', edfname);
    % KbName('UnifyKeyNames');
    % keyEsc = KbName('ESCAPE');
    % keySpace = KbName('space');
    % enter Eyetracker camera setup mode, calibration and validation
    EyelinkDoTrackerSetup(el);
    KbWait;

    pracnewexp3_ac %练习

    Eyelink('Message', 'Start formal experiment');
    i=0;
    while i<trialnum
        i=i+1;

        if mod(i,24)==1 && i~=1
            Screen('DrawTexture', window, restimage, [], rectguide); %休息指导语
            bltext=num2str(floor(i/24));
            bl=Screen('TextBounds',window,bltext);
            Screen('DrawText', window, bltext,xcenter-bl(3)/2, ycenter-300-bl(4)/2, 255);
            Screen('Flip', window);

            while 1
                [keyIsDown,secs, keyCode] = KbCheck;
                if keyCode(Q_key)
                    sca;
                    error('User quit');
                end
                if keyCode(space_key)
                    break
                end
                if keyCode(P_key)
                    EyelinkDoTrackerSetup(el);
                    KbWait;
                    break
                end
            end
        end

        %开始记录眼动数据；一般放到每个试次的开头
        Eyelink('StartRecording');
        eye_used = Eyelink('EyeAvailable'); % get eye that's tracked
        if eye_used == el.BINOCULAR % if both eyes are tracked
            eye_used = el.LEFT_EYE; % use left eye
        end

        Eyelink('Message', 'TRIAL ID %d',i);

        for k=1:5
            displayrect{k}=CenterRectOnPoint(stimulusrect,xcenter+xsearch(i,k),ycenter+ysearch(i,k));
            currentshape=alltrials{i,(find(alltrials{i,10}==k))+4}(3);
            oridisplayrect{k}=CenterRectOnPoint(orirect,xcenter+xsearch(i,k)+allorirect(currentshape,1),...
                ycenter+ysearch(i,k)+allorirect(currentshape,2));
        end

        %屏幕上画框
        Eyelink('Command', 'clear_screen 0');
        Eyelink('Command', 'draw_box %d %d %d %d 15',round(fixeyerect(1)),round(fixeyerect(2)),...
            round(fixeyerect(3)),round(fixeyerect(4)));
        for k=1:5
            Eyelink('Command', 'draw_box %d %d %d %d 15',round(displayrect{k}(1)),round(displayrect{k}(2)),...
                round(displayrect{k}(3)),round(displayrect{k}(4)));
        end
        
        % Screen('DrawTexture', window, colortemplate(alltrials{i,3}), [], templaterect{templateorder(i)});
        % Screen('DrawTexture', window, shapetemplate(alltrials{i,4}), [], templaterect{setdiff(1:2,templateorder(i))});
        Screen('DrawTexture', window, allstimulus(alltrials{i,3},alltrials{i,4}) , [],...
            templaterect);
        Screen('DrawTexture', window, fixation, [], fixationrect);

        Eyelink('Message', 'template display');

        Screen('Flip', window);

        % imageArray=Screen('GetImage',window,[]);
        % imwrite(imageArray,['template',num2str(i),'.png']);

        temtime=GetSecs; %700ms模板
        while GetSecs-temtime<=0.7
            [keyIsDown,secs, keyCode] = KbCheck;
            if keyCode(Q_key)
                sca;
                error('User quit');
            end
        end

        Screen('DrawTexture', window, fixation, [], fixationrect);

        Eyelink('Message', 'post-template interval');

        Screen('Flip', window);
        isitime=GetSecs; %700ms空屏
        while GetSecs-isitime<=0.7
            [keyIsDown,secs, keyCode] = KbCheck;
            if keyCode(Q_key)
                sca;
                error('User quit');
            end
        end

        fixation_duration_threshold=0.5;
        ncount=1;
        TimeMat=NaN(1,10000);
        mx=0;
        my=0;

        uv=1;
        while 1%ncount < 5000
            error=Eyelink('CheckRecording');
            if(error~=0)
                break;
            end

            if Eyelink( 'NewFloatSampleAvailable') > 0
                % get the sample in the form of an event structure
                evt = Eyelink( 'NewestFloatSample');
                if eye_used ~= -1 % do we know which eye to use yet?
                    % if we do, get current gaze position from sample
                    x = evt.gx(eye_used+1); % +1 as we're accessing MATLAB array
                    y = evt.gy(eye_used+1);
                    % do we have valid data and is the pupil visible?
                    if x~=el.MISSING_DATA && y~=el.MISSING_DATA && evt.pa(eye_used+1)>0
                        mx=x;
                        my=y;
                    end
                end
            end

            if (mx-xcenter)^2+(my-ycenter)^2 <= (fixeyelength/2)^2 %圆
                % (mx > fixeyerect(1) && mx < fixeyerect(3)) && (my > fixeyerect(2) && my < fixeyerect(4))
                TimeMat(ncount)=GetSecs;
                if (TimeMat(ncount)-TimeMat(1))>fixation_duration_threshold
                    uv=0;
                    break;
                end

                ncount=ncount+1;
            else
                ncount=1;
            end

            [keyIsDown,secs, keyCode] = KbCheck;
            if keyCode(P_key)
                EyelinkDoTrackerSetup(el);
                KbWait;
                break
            end

            WaitSecs(0.001);
        end

        if uv %循环中校正
            % enter Eyetracker camera setup mode, calibration and validation
%             EyelinkDoTrackerSetup(el);
%             KbWait;
            i=i-1;
            continue
        end

        for c=1:5
            Screen('DrawTexture', window,...
                allstimulus(alltrials{i,c+4}(2),alltrials{i,c+4}(3)),...
                [], displayrect{alltrials{i,10}(c)});
            Screen('DrawTexture',window,...
                oriimage(alltrials{i,c+4}(1)), [], oridisplayrect{alltrials{i,10}(c)});
        end
        Screen('DrawTexture', window, fixation, [], fixationrect);

        Eyelink('Message', 'search display');

        Screen('Flip', window);

        % imageArray=Screen('GetImage',window,[]);
        % imwrite(imageArray,['searchdisplay',num2str(i),'.png']);

        rtstart=GetSecs;%开始计时
        while 1
            [keyIsDown,secs, keyCode] = KbCheck;
            if keyCode(Q_key)
                sca;
                error('User quit');
            end
            if keyCode(Up_key)

                Eyelink('Message', 'finish response');

                rt(i)=GetSecs-rtstart;
                resp(i)=1; %resp这里1永远代表Up
                break
            end
            if keyCode(Down_key)

                Eyelink('Message', 'finish response');

                rt(i)=GetSecs-rtstart;
                resp(i)=2; %resp这里2永远代表Down
                break
            end
            if keyCode(Left_key)

                Eyelink('Message', 'finish response');

                rt(i)=GetSecs-rtstart;
                resp(i)=3; %resp这里3永远代表Left
                break
            end
            if keyCode(Right_key)

                Eyelink('Message', 'finish response');

                rt(i)=GetSecs-rtstart;
                resp(i)=4; %resp这里4永远代表Right
                break
            end
        end
        
        Screen('DrawTexture', window, fixation, [], fixationrect);

        Eyelink('Message', 'END ID %d',i);

        Screen('Flip', window);

        %暂停记录眼动数据；一般放到每个试次的结尾
        Eyelink('Stoprecording');

        intertime=GetSecs; %试次间隔
        while GetSecs-intertime<=0.8+rand(1)*0.4
            [keyIsDown,secs, keyCode] = KbCheck;
            if keyCode(Q_key)
                sca;
                error('User quit');
            end
        end
    end

    %关闭眼动文件；一般放到实验结束的部分
    Eyelink('CloseFile');
    try
        fprintf('Receiving data file ''%s''\n', edfname );
        status=Eyelink('ReceiveFile');
        if status > 0
            fprintf('ReceiveFile status %d\n', status);
        end
        if 2==exist(edfname, 'file')
            fprintf('Data file ''%s'' can be found in ''%s''\n', edfname, pwd );
        end
    catch rdf
        fprintf('Problem receiving data file ''%s''\n', edfname );
        rdf;
    end

    rt=rt*1000;
    acc=zeros(trialnum,1);
    acori=cell2mat(alltrials(:,2));
    for i=1:4
        acc(resp==acori)=1;
    end 

    save([filename,'.mat'])

    Screen('DrawTexture', window, endimage, [], rectguide); %结束
    Screen('Flip', window);
    while 1
        [keyIsDown,secs, keyCode] = KbCheck;
        if keyCode(space_key)
            break
        end
    end

    sca
catch
    ShowCursor;
    sca
    psychrethrow(psychlasterror);
end