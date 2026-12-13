Screen('TextSize', window, 50);

prac=1;
while prac
    praccond=fullfact([3,4]); %3种条件,4种正确答案
    %实验条件编号：1两种，2颜色，3形状

    practrialnum=24;
    praccond=repmat(praccond,2,1);
    praccond=[praccond,randi(6,practrialnum,2)]; %颜色 形状
    %practemplateorder=randi(2,practrialnum,1); %template呈现左右
    pracrandomangle=randi(72,practrialnum,1)-1; %0到71度随机旋转
    pracrandomangle=repmat(pracrandomangle,1,5);
    theta=0:2*pi/5:8*pi/5; %未旋转前最右边的为1，逆时针
    theta=repmat(theta,practrialnum,1);
    practheta=theta+pracrandomangle/180*pi;
    [pracxsearch,pracysearch]=pol2cart(practheta,displayradius);

    pracrt=zeros(practrialnum,1);
    pracresp=zeros(practrialnum,1);

    pracdisplaylist=cell(practrialnum,6); %目标一定在第一列，第六列为呈现位置顺序

    for i=1:length(praccond)
        switch praccond(i,1)
            case 1 %redundant
                pracdisplaylist{i,1}=praccond(i,2:4); %目标的方向、颜色、形状
                othercolor=shuffle(setdiff(1:6,praccond(i,3)));
                othershape=shuffle(setdiff(1:6,praccond(i,4)));

            case 2 %颜色对
                othershape=shuffle(setdiff(1:6,praccond(i,4)));
                targetshape=othershape(end);
                pracdisplaylist{i,1}=[praccond(i,2:3),targetshape];
                othercolor=shuffle(setdiff(1:6,praccond(i,3)));

            case 3 %形状对
                othercolor=shuffle(setdiff(1:6,praccond(i,3)));
                targetcolor=othercolor(end);
                pracdisplaylist{i,1}=[praccond(i,2),targetcolor,praccond(i,4)];
                othershape=shuffle(setdiff(1:6,praccond(i,4)));
        end
        othercolor(end)=[];
        othershape(end)=[];
        otherori=randi(4,4,1); %四种方向随机
        otherall=[otherori,othercolor',othershape'];
        for j=1:4
            pracdisplaylist{i,j+1}=otherall(j,:);
        end

        pracdisplaylist{i,6}=randperm(5,5);
    end

    praccond=num2cell(praccond);
    pracalltrials=[praccond,pracdisplaylist]; %条件、朝向、颜色、形状
    pracalltrials=shuffle(pracalltrials);

    Eyelink('Message', 'Start practice');
    i=0;
    while i<practrialnum
        i=i+1;

        %开始记录眼动数据；一般放到每个试次的开头
        Eyelink('StartRecording');
        eye_used = Eyelink('EyeAvailable'); % get eye that's tracked
        if eye_used == el.BINOCULAR % if both eyes are tracked
            eye_used = el.LEFT_EYE; % use left eye
        end

        Eyelink('Message', 'TRIAL ID %d',i);

        for k=1:5
            displayrect{k}=CenterRectOnPoint(stimulusrect,xcenter+pracxsearch(i,k),ycenter+pracysearch(i,k));
            currentshape=pracalltrials{i,(find(pracalltrials{i,10}==k))+4}(3);
            oridisplayrect{k}=CenterRectOnPoint(orirect,xcenter+pracxsearch(i,k)+allorirect(currentshape,1),...
                ycenter+pracysearch(i,k)+allorirect(currentshape,2));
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
                %(mx > fixeyerect(1) && mx < fixeyerect(3)) && (my > fixeyerect(2) && my < fixeyerect(4))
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
                allstimulus(pracalltrials{i,c+4}(2),pracalltrials{i,c+4}(3)),...
                [], displayrect{pracalltrials{i,10}(c)});
            Screen('DrawTexture',window,...
                oriimage(pracalltrials{i,c+4}(1)), [], oridisplayrect{pracalltrials{i,10}(c)});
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

                pracrt(i)=GetSecs-rtstart;
                pracresp(i)=1; %resp这里1永远代表Up
                break
            end
            if keyCode(Down_key)

                Eyelink('Message', 'finish response');

                pracrt(i)=GetSecs-rtstart;
                pracresp(i)=2; %resp这里2永远代表Down
                break
            end
            if keyCode(Left_key)

                Eyelink('Message', 'finish response');

                pracrt(i)=GetSecs-rtstart;
                pracresp(i)=3; %resp这里3永远代表Left
                break
            end
            if keyCode(Right_key)

                Eyelink('Message', 'finish response');

                pracrt(i)=GetSecs-rtstart;
                pracresp(i)=4; %resp这里4永远代表Right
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
    pracacc=zeros(practrialnum,1);
    pracacori=cell2mat(pracalltrials(:,2));
    for i=1:4
        pracacc(pracresp==pracacori)=1;
    end

    feedbacktext=num2str(mean(pracacc));
    feedback=Screen('TextBounds',window,feedbacktext);
    Screen('DrawText', window, feedbacktext,xcenter-feedback(3)/2, ycenter-feedback(4)/2, 255);
    Screen(window,'Flip' );
    while 1
        [keyIsDown,secs, keyCode] = KbCheck;
        if keyCode(Q_key)
            sca;
            error('User quit');
        end
        if keyCode(space_key) %结束练习
            prac=0;
            WaitSecs(3);
            break
        end
        if keyCode(P_key) %结束练习并校正
            EyelinkDoTrackerSetup(el);
            KbWait;
            prac=0;
            WaitSecs(3);
            break
        end
        if keyCode(F_key) %重新练习
            Eyelink('Message', 'Re practice');
            Screen(window,'Flip' );
            WaitSecs(3);
            break
        end
    end
end

Eyelink('Message', 'End practice');