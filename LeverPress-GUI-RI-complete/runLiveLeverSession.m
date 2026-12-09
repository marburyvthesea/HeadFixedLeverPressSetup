function [results,pressEvents,session] = runLiveLeverSession(settings)
% IMMEDIATE/OMISSION/VI sessions for the unified buffered/GUI controller.
% VI is the repository's free-running variable-interval schedule (distinct
% from the trial-onset RI task): results has one row per cycle, pressEvents one row per
% press of either lever (Phase REWARD/EARLY/LATE/TIMEOUT/UNSELECTED), and the
% MAT file also holds viSchedule (cycle onsets, availability offsets) and
% viRewards (rewarded press and valve-opening times).
% Detection times come from Arduino millis(), never from MATLAB receipt time.
% OMISSION reward/time limits are enforced by the shared Arduino firmware.
% IMMEDIATE/VI count caps request STOP after parsing; queued records and an
% already-started pulse are drained. TRIAL/WINDOW/RI use the silent BATCH runner.
[settings,control] = liveSettings(settings);
s = []; rx = ''; serialLog = -1; sessionClock = []; checkpointClock = [];
stopAcknowledged = false; originMs = NaN; bytesReceived = 0; linesReceived = 0;
currentTrial = 0; currentStartMs = NaN; currentReward = false; lastPressNumber = 0;
viIntervalMs = NaN; viRewardDelayMs = NaN; viOffsetMs = NaN; viCyclePresses = 0;
viCycleActive = 0; viValveOpens = 0; viEnded = false;
viSchedule = emptyViSchedule(); viRewards = emptyViRewards();
if settings.taskMode=="VI"
    viIntervalMs = round(1000*settings.viIntervalSec);
    viRewardDelayMs = round(1000*settings.viRewardDelaySec);
end
resources = containers.Map('KeyType','char','ValueType','any');
resources('Serial') = []; resources('Video') = []; resources('Writer') = [];
resources('SerialLog') = -1; resources('StopAcknowledged') = false;
results = emptyLiveResults(); pressEvents = emptyLiveEvents();
stamp = string(datetime('now','Format','yyyyMMdd_HHmmss_SSS'));
folder = fullfile(settings.videoFolder,settings.mouseID+"_"+stamp);
[ok,message] = mkdir(folder); assert(ok,'Cannot create session folder: %s',message);
matFile = fullfile(folder,settings.outFileBase+"_live.mat");
session = struct('TaskMode',settings.taskMode,'Settings',settings,'OutputFolder',folder, ...
    'MatFile',matFile,'Start',NaT,'End',NaT,'Error',"",'ErrorIdentifier',"", ...
    'ErrorReport',"",'StopReason',"",'DeviceStopReason',"", ...
    'StopAcknowledged',false,'DeviceSolenoidMs',NaN, ...
    'DeviceOmissionLimitsConfigured',false, ...
    'RecoveredFiles',strings(0,1),'SerialBytes',0,'SerialLines',0);
cleanup = onCleanup(@() releaseLiveResources(resources,settings.recordVideo));
try
    serialLog = fopen(fullfile(folder,'serial.log'),'w');
    assert(serialLog>=0,'Cannot create serial log.'); resources('SerialLog') = serialLog;
    s = serialport(settings.portName,settings.baudRate,'Timeout',settings.ackTimeout);
    resources('Serial') = s; configureTerminator(s,"LF");
    try setDTR(s,true); catch dtrError
        warning('LeverLive:DTR','Could not set DTR: %s',dtrError.message);
    end
    pause(2); flush(s); rx = '';
    emit("Connecting to Arduino (STOP only)...");
    connectClock = tic; connected = false;
    while toc(connectClock)<settings.readyTimeout
        writeline(s,"STOP");
        try
            waitReply("ACK_STOP",min(1.5,settings.ackTimeout),true);
            connected = true; break;
        catch connectError
            if ~strcmp(connectError.identifier,'LeverLive:Timeout'), rethrow(connectError); end
        end
    end
    assert(connected,'No ACK_STOP. Check COM port, Serial Monitor and unified firmware.');
    stopAcknowledged = true;
    recoverRetainedBatch();
    capabilities = request("GET_CAPABILITIES","CAPABILITIES");
    assert(numel(capabilities)==3 && capabilities(2)=="GUI1", ...
        'Upload the GUI-compatible unified leverTaskControllerWindow.ino.');
    pulse = unsignedValues(capabilities(3)); assert(pulse>0,'Invalid device valve duration.');
    session.DeviceSolenoidMs = pulse;
    try
        request("SET_TASK,"+settings.taskMode,"ACK_TASK",["ACK_TASK",settings.taskMode]);
    catch taskError
        if settings.taskMode=="VI" && contains(string(taskError.message),"INVALID_TASK")
            error('LeverLive:Firmware', ...
                'This controller has no VI task. Upload the updated leverTaskControllerWindow.ino.');
        end
        rethrow(taskError);
    end
    request("SET_ACTIVE,"+settings.activeLevers,"ACK_ACTIVE",["ACK_ACTIVE",settings.activeLevers]);
    if settings.taskMode=="OMISSION"
        values = sprintf('%d,%d,%d,%d,%d',round(1000*settings.omissionIntervalSec), ...
            round(1000*settings.resetDelaySec),round(1000*settings.interTrialDelaySec), ...
            round(1000*settings.buzzerSeconds),settings.buzzerFrequencyHz);
        request("SET_OMISSION,"+values,"ACK_OMISSION",split("ACK_OMISSION,"+values,","));
        rewardLimit = settings.maxWaterDeliveries;
        if isinf(rewardLimit), rewardLimit = 0; end
        limits = sprintf('%.0f,%.0f',rewardLimit,round(60000*settings.sessionMinutes));
        try
            request("SET_OMISSION_LIMITS,"+limits,"ACK_OMISSION_LIMITS", ...
                split("ACK_OMISSION_LIMITS,"+limits,","));
        catch limitError
            if strcmp(limitError.identifier,'LeverLive:Controller') && contains(limitError.message,'UNKNOWN_COMMAND')
                error('LeverLive:OmissionFirmware', ...
                    ['Upload the updated unified leverTaskControllerWindow.ino before running omission. ' ...
                    'That same firmware supports every GUI task and enforces omission reward/time limits.']);
            end
            rethrow(limitError);
        end
        session.DeviceOmissionLimitsConfigured = true;
        request("SET_PRESS_LOG,EVENTS","ACK_PRESS_LOG",["ACK_PRESS_LOG","EVENTS"]);
    elseif settings.taskMode=="VI"
        values = sprintf('%d,%d,%d,%d,%d,%d',viIntervalMs,round(1000*settings.viToneSeconds), ...
            settings.viToneFrequencyHz,viRewardDelayMs,round(1000*settings.viTimeoutSec), ...
            settings.sessionRandomSeed);
        request("SET_VI,"+values,"ACK_VI",split("ACK_VI,"+values,","));
        request("SET_PRESS_LOG,OFF","ACK_PRESS_LOG",["ACK_PRESS_LOG","OFF"]);
    else
        request("SET_PRESS_LOG,OFF","ACK_PRESS_LOG",["ACK_PRESS_LOG","OFF"]);
    end
    if wantsStop(), error('LeverLive:Cancelled','Stopped before session start.'); end
    if settings.recordVideo || settings.showVideoPreview
        vid = videoinput(char(settings.videoAdaptor),settings.videoDevice,char(settings.videoFormat));
        resources('Video') = vid; source = getselectedsource(vid);
        if strlength(settings.cameraFrameRate)>0, source.FrameRate = char(settings.cameraFrameRate); end
        vid.ReturnedColorSpace = 'grayscale';
        if settings.recordVideo
            writer = VideoWriter(fullfile(folder,settings.mouseID+"_T.avi"),'Motion JPEG AVI');
            resources('Writer') = writer;
            writer.FrameRate = settings.savedVideoFrameRate; writer.Quality = 75;
            vid.LoggingMode = 'disk'; vid.DiskLogger = writer;
            vid.FramesPerTrigger = Inf; triggerconfig(vid,'immediate'); start(vid);
        end
        if settings.showVideoPreview, preview(vid); end
    end
    if wantsStop(), error('LeverLive:Cancelled','Stopped before session start.'); end
    session.Start = datetime('now'); sessionClock = tic; checkpointClock = tic;
    stopAcknowledged = false;
    request("START","ACK_START","ACK_START");
    emit(settings.taskMode+" session started.");
    if settings.taskMode=="VI"
        emit(sprintf('VI%g: tone %g s at %d Hz, reward %g s after the press, timeout %g s, seed %d.', ...
            settings.viIntervalSec,settings.viToneSeconds,settings.viToneFrequencyHz, ...
            settings.viRewardDelaySec,settings.viTimeoutSec,settings.sessionRandomSeed));
    end
    checkpoint();
    while true
        drawnow limitrate;
        reason = stopReason();
        if reason~="", session.StopReason = reason; stopController(); break; end
        line = receive();
        if line~="", processEvent(split(line,",")); else, pause(0.001); end
        if stopAcknowledged
            if session.DeviceStopReason~="", session.StopReason = session.DeviceStopReason;
            else, session.StopReason = "Controller stopped"; end
            break;
        end
        if toc(checkpointClock)>=1
            checkpoint(); checkpointClock = tic;
        end
    end
catch err
    if strcmp(err.identifier,'LeverLive:Cancelled')
        session.StopReason = "User requested stop";
    else
        session.Error = string(err.message); session.ErrorIdentifier = string(err.identifier);
        session.ErrorReport = string(getReport(err,'extended','hyperlinks','off'));
        if session.StopReason=="", session.StopReason = "Error"; end
        warning('LeverLive:SessionError','%s',err.message);
    end
end
if ~isempty(s)
    try stopController(); catch stopError
        warning('LeverLive:Stop','Could not confirm STOP: %s',stopError.message);
    end
end
resources('StopAcknowledged') = stopAcknowledged;
releaseLiveResources(resources,settings.recordVideo); s = []; serialLog = -1;
clear cleanup;
session.End = datetime('now'); session.StopAcknowledged = stopAcknowledged;
session.SerialBytes = bytesReceived; session.SerialLines = linesReceived;
if settings.taskMode=="VI"
    if currentTrial>0 && ~viEnded
        % The controller always sends VI_END when it stops a running VI session.
        finishViCycle(NaN,false);
        session.Error = strtrim(session.Error+" VI_END summary was not received; counts are unverified.");
    end
    session.ViSchedule = viSchedule; session.ViRewards = viRewards;
end
try
    checkpoint();
    if width(results)>0, writetable(results,fullfile(folder,settings.outFileBase+"_trials.csv")); end
    if width(pressEvents)>0, writetable(pressEvents,fullfile(folder,settings.outFileBase+"_presses.csv")); end
    if settings.taskMode=="VI"
        writetable(viSchedule,fullfile(folder,settings.outFileBase+"_vi_cycles.csv"));
        writetable(viRewards,fullfile(folder,settings.outFileBase+"_vi_rewards.csv"));
    end
catch exportError
    session.Error = session.Error+" Export: "+string(exportError.message);
    warning('LeverLive:Export','Export failed: %s',exportError.message);
end
emit("Session output: "+string(folder));
if session.Error~="", emit("Session error: "+session.Error); end

    function emit(message)
        fprintf('%s\n',message);
        if ~isempty(control.StatusFcn)
            try control.StatusFcn(string(message)); catch callbackError
                warning('LeverLive:Status','Status callback failed: %s',callbackError.message);
            end
        end
    end
    function yes = wantsStop()
        yes = false;
        if ~isempty(control.ShouldStopFcn), yes = logical(control.ShouldStopFcn()); end
        assert(isscalar(yes),'Stop callback must return a scalar.');
    end
    function reason = stopReason()
        reason = "";
        if wantsStop(), reason = "User requested stop";
        elseif toc(sessionClock)>=settings.sessionMinutes*60, reason = "Session time limit";
        elseif waterCount()>=settings.maxWaterDeliveries, reason = "Water delivery cap";
        elseif settings.taskMode=="IMMEDIATE" && sum(results.ActivePresses)>=settings.maxPresses
            reason = "Active press cap";
        end
    end
    function count = waterCount()
        % VI rewards are counted when the valve opens, not when a cycle closes.
        if settings.taskMode=="VI", count = viValveOpens; else, count = sum(results.WaterDelivered); end
    end
    function tokens = request(command,prefix,exact)
        if nargin<3, exact = strings(0,1); end
        writeline(s,command); tokens = waitReply(prefix,settings.ackTimeout,false);
        if ~isempty(exact)
            assert(isequal(tokens(:),string(exact(:))),'Acknowledgment differs from requested settings.');
        end
    end
    function tokens = waitReply(prefix,timeout,allowStartup)
        replyClock = tic;
        while toc(replyClock)<timeout
            drawnow limitrate;
            line = receive();
            if line=="", pause(0.001); continue; end
            tokens = split(line,",");
            if tokens(1)==prefix || (prefix=="BATCH" && ismember(tokens(1),["BATCH_EMPTY","BATCH_READY"]))
                return;
            end
            if allowStartup && tokens(1)=="READY", continue; end
            controllerError(tokens);
            if allowStartup, continue; end
            assert(tokens(1)=="ACK_STOP",'Unexpected setup reply: %s',line);
        end
        error('LeverLive:Timeout','No reply for %s.',prefix);
    end
    function line = receive()
        count = s.NumBytesAvailable;
        if count>0
            bytes = read(s,count,'uint8'); rx = [rx char(bytes(:)')];
            bytesReceived = bytesReceived+numel(bytes);
        end
        assert(numel(rx)<=65536,'Serial receive backlog is invalid.');
        line = ""; pos = find(rx==char(10),1);
        if isempty(pos), return; end
        line = string(strtrim(rx(1:pos-1))); rx = rx(pos+1:end);
        linesReceived = linesReceived+1;
        if serialLog>=0 && line~="", fprintf(serialLog,'%s\t%s\n',char(datetime('now')),char(line)); end
        if isLeverBridgeDiagnostic(line)
            fprintf('[USB bridge diagnostic] %s\n',line); line = "";
        end
    end
    function stopController()
        if isempty(s) || stopAcknowledged, return; end
        writeline(s,"STOP"); stopClock = tic;
        while toc(stopClock)<settings.ackTimeout
            drawnow limitrate;
            line = receive();
            if line=="", pause(0.001); continue; end
            tokens = split(line,",");
            if tokens(1)=="ACK_STOP", stopAcknowledged = true; return; end
            processEvent(tokens);
        end
        warning('LeverLive:StopTimeout','STOP acknowledgment was not received.');
    end
    function processEvent(tokens)
        controllerError(tokens);
        kind = tokens(1);
        if kind=="PRESS"
            assert(settings.taskMode=="IMMEDIATE" && numel(tokens)==5,'Unexpected PRESS record.');
            v = unsignedValues(tokens(2:end));
            assert(v(1)==lastPressNumber+1 && ismember(v(2),[1 2]) && ismember(v(3),[0 1]), ...
                'Invalid or missing immediate press record.');
            lastPressNumber = v(1); selected = selectedLever(v(2));
            assert(~v(3) || selected,'Inactive lever commanded water.');
            if isnan(originMs), originMs = v(4); end
            appendEvent(0,v(2),v(4),NaN,false,selected,selected,"IMMEDIATE",v(1));
            appendResult(v(1),v(4),v(4),1,double(selected),v(3),true,"PRESS");
            emit(sprintf('Press %d: lever=%d, reward=%d.',v(1),v(2),v(3)));
        elseif kind=="INTERVAL_START"
            assert(settings.taskMode=="OMISSION" && numel(tokens)==3,'Unexpected interval start.');
            v = unsignedValues(tokens(2:end));
            assert(currentTrial==0 && v(1)>=1,'Overlapping omission intervals.');
            currentTrial = v(1); currentStartMs = v(2); currentReward = false;
            if isnan(originMs), originMs = currentStartMs; end
            emit(sprintf('Omission interval %d started.',currentTrial));
        elseif kind=="OMISSION_PRESS"
            assert(settings.taskMode=="OMISSION" && numel(tokens)==4,'Unexpected omission press.');
            v = unsignedValues(tokens(2:end));
            assert(v(1)==currentTrial && currentTrial>0 && ismember(v(2),[1 2]), ...
                'Omission press does not match the active interval.');
            elapsed = mod(v(3)-currentStartMs,2^32);
            assert(elapsed<round(1000*settings.omissionIntervalSec),'Omission press follows its deadline.');
            appendEvent(v(1),v(2),v(3),elapsed,true,selectedLever(v(2)),false,"OMISSION",NaN);
        elseif kind=="LEVER_PRESS"
            % Legacy selected-lever notification duplicates OMISSION_PRESS.
            assert(settings.taskMode=="OMISSION" && numel(tokens)==4,'Unexpected LEVER_PRESS.');
            v = unsignedValues(tokens(2:end));
            assert(v(1)==currentTrial && selectedLever(v(2)), 'Unexpected resetting lever.');
        elseif kind=="REWARD"
            assert(settings.taskMode=="OMISSION" && numel(tokens)==2,'Unexpected reward record.');
            v = unsignedValues(tokens(2)); assert(v==currentTrial && ~currentReward,'Duplicate or mismatched reward.');
            currentReward = true;
        elseif kind=="INTERVAL_RESET"
            assert(settings.taskMode=="OMISSION" && numel(tokens)==2,'Unexpected reset record.');
            assert(unsignedValues(tokens(2))==currentTrial,'Mismatched interval reset.');
        elseif kind=="INTERVAL_END"
            assert(settings.taskMode=="OMISSION" && numel(tokens)==4,'Unexpected interval end.');
            id = unsignedValues(tokens(2)); count = unsignedValues(tokens(4)); outcome = tokens(3);
            assert(id==currentTrial && currentTrial>0 && ismember(outcome,["RESET","REWARD","ABORT"]), ...
                'Invalid interval end.');
            mask = pressEvents.Trial==id;
            assert(sum(mask)==count,'Omission event count differs from controller interval count.');
            activeCount = sum(pressEvents.SelectedLever(mask));
            assert((outcome=="REWARD")==currentReward,'Omission reward record is inconsistent.');
            if outcome=="REWARD"
                assert(activeCount==0,'A resetting press occurred in a rewarded interval.');
                endMs = mod(currentStartMs+round(1000*settings.omissionIntervalSec),2^32);
            elseif outcome=="RESET"
                assert(activeCount==1,'Reset interval should have one selected-lever press.');
                resetEvents = pressEvents.ArduinoMs(mask & pressEvents.SelectedLever);
                endMs = resetEvents(end);
            else
                % The legacy abort summary has no Arduino end timestamp.
                endMs = NaN;
            end
            appendResult(id,currentStartMs,endMs,count,activeCount,double(currentReward),outcome~="ABORT",outcome);
            emit(sprintf('Omission interval %d: %s, presses=%d.',id,outcome,count));
            currentTrial = 0; currentStartMs = NaN; currentReward = false;
        elseif kind=="OMISSION_STOP"
            assert(settings.taskMode=="OMISSION" && numel(tokens)==2 && currentTrial==0 && ...
                ismember(tokens(2),["REWARD_LIMIT","TIME_LIMIT"]),'Invalid omission stop report.');
            if tokens(2)=="REWARD_LIMIT"
                assert(isfinite(settings.maxWaterDeliveries) && ...
                    sum(results.WaterDelivered)==settings.maxWaterDeliveries, ...
                    'Device reward limit differs from saved reward count.');
                reason = "Water delivery cap";
            else
                reason = "Session time limit";
            end
            session.DeviceStopReason = reason; session.StopReason = reason;
            emit("Arduino stopped omission: "+reason+".");
        elseif kind=="VI_CYCLE"
            assert(settings.taskMode=="VI" && numel(tokens)==4,'Unexpected VI cycle record.');
            v = unsignedValues(tokens(2:end));
            assert(~viEnded && v(1)==currentTrial+1 && v(3)<viIntervalMs,'Invalid or missing VI cycle record.');
            if currentTrial>0
                assert(mod(v(2)-currentStartMs,2^32)>=viIntervalMs,'A VI cycle ended early.');
                finishViCycle(v(2),true);
            end
            currentTrial = v(1); currentStartMs = v(2); viOffsetMs = v(3);
            currentReward = false; viCyclePresses = 0; viCycleActive = 0;
            if isnan(originMs), originMs = currentStartMs; end
            row = table(v(1),v(2),v(3),mod(v(2)+v(3),2^32),mod(v(2)-originMs,2^32)/1000,datetime('now'), ...
                'VariableNames',viSchedule.Properties.VariableNames);
            viSchedule = [viSchedule;row];
        elseif kind=="VI_PRESS"
            assert(settings.taskMode=="VI" && numel(tokens)==6,'Unexpected VI press record.');
            v = unsignedValues(tokens([2 3 5 6])); phase = tokens(4);
            assert(~viEnded && currentTrial>0 && v(1)==lastPressNumber+1 && ismember(v(2),[1 2]) && ...
                v(3)==currentTrial && ismember(phase,["REWARD","EARLY","LATE","TIMEOUT","UNSELECTED"]), ...
                'Invalid or missing VI press record.');
            lastPressNumber = v(1); selected = selectedLever(v(2));
            elapsed = mod(v(4)-currentStartMs,2^32);
            assert(elapsed<viIntervalMs,'A VI press lies outside its cycle.');
            assert((phase=="UNSELECTED")==~selected,'VI press class contradicts the lever selection.');
            if phase=="REWARD"
                assert(~currentReward && elapsed>=viOffsetMs,'VI reward contradicts the schedule.');
                currentReward = true;
            elseif phase=="EARLY"
                assert(~currentReward && elapsed<viOffsetMs,'VI early press contradicts the schedule.');
            elseif phase=="LATE"
                assert(currentReward,'VI late press precedes the reward of its cycle.');
            end
            viCyclePresses = viCyclePresses+1; viCycleActive = viCycleActive+double(selected);
            appendEvent(v(3),v(2),v(4),elapsed,true,selected,phase=="REWARD",phase,v(1));
            if phase=="REWARD"
                emit(sprintf('VI cycle %d: press %d on lever %d earned the reward.',v(3),v(1),v(2)));
            end
        elseif kind=="VI_REWARD"
            assert(settings.taskMode=="VI" && numel(tokens)==6,'Unexpected VI reward record.');
            v = unsignedValues(tokens(2:end));
            match = pressEvents.PressNumber==v(2);
            assert(v(1)==viValveOpens+1 && sum(match)==1 && ~ismember(v(2),viRewards.PressNumber), ...
                'Invalid, missing or duplicate VI reward record.');
            assert(pressEvents.Qualifying(match) && pressEvents.Trial(match)==v(3) && ...
                pressEvents.ArduinoMs(match)==v(4),'VI reward does not match a rewarded press.');
            delay = mod(v(5)-v(4),2^32);
            assert(delay>=viRewardDelayMs,'VI valve opened before the configured reward delay.');
            viValveOpens = v(1);
            row = table(v(1),v(2),v(3),v(4),v(5),delay,true,datetime('now'), ...
                'VariableNames',viRewards.Properties.VariableNames);
            viRewards = [viRewards;row];
            % A delayed opening may arrive after this cycle's row was saved.
            % Keep checkpoint delivery counts based on actual valve commands.
            results.WaterDelivered(results.Trial==v(3)) = 1;
        elseif kind=="VI_REWARD_CANCELLED"
            assert(settings.taskMode=="VI" && numel(tokens)==4,'Unexpected VI cancellation record.');
            v = unsignedValues(tokens(2:end));
            match = pressEvents.PressNumber==v(1);
            assert(sum(match)==1 && pressEvents.Qualifying(match) && pressEvents.Trial(match)==v(2) && ...
                pressEvents.ArduinoMs(match)==v(3) && ~ismember(v(1),viRewards.PressNumber), ...
                'VI cancellation does not match a pending reward.');
            row = table(NaN,v(1),v(2),v(3),NaN,NaN,false,datetime('now'), ...
                'VariableNames',viRewards.Properties.VariableNames);
            viRewards = [viRewards;row];
            emit(sprintf('VI: reward for press %d was cancelled by STOP before the valve opened.',v(1)));
        elseif kind=="VI_END"
            assert(settings.taskMode=="VI" && numel(tokens)==7,'Unexpected VI summary record.');
            v = unsignedValues(tokens(2:end));
            assert(~viEnded && currentTrial>0 && v(1)==currentTrial,'Invalid VI summary record.');
            finishViCycle(v(2),false);
            earned = sum(pressEvents.Qualifying); cancelled = sum(~viRewards.Delivered);
            assert(v(3)==height(pressEvents) && v(4)==earned && v(5)==viValveOpens && ...
                v(6)==cancelled && earned==viValveOpens+cancelled, ...
                'VI controller summary differs from the received records.');
            assert(sum(results.WaterDelivered)==viValveOpens, ...
                'VI result delivery counts differ from received valve openings.');
            viEnded = true;
            emit(sprintf('VI session: %d cycles, %d presses, %d rewards delivered, %d cancelled.', ...
                v(1),v(3),v(5),v(6)));
        elseif kind=="ACK_STOP"
            stopAcknowledged = true;
        else
            error('LeverLive:Record','Unexpected session record: %s',join(tokens,","));
        end
    end
    function finishViCycle(endMs,completed)
        % EARNED: a press collected this cycle's reward. MISSED: it went uncollected.
        if currentReward, outcome = "EARNED"; else, outcome = "MISSED"; end
        delivered = any(viRewards.Cycle==currentTrial & viRewards.Delivered);
        appendResult(currentTrial,currentStartMs,endMs,viCyclePresses,viCycleActive, ...
            double(delivered),completed,outcome);
        emit(sprintf('VI cycle %d: %s, presses=%d.',currentTrial,outcome,viCyclePresses));
        currentTrial = 0; currentStartMs = NaN; currentReward = false;
        viCyclePresses = 0; viCycleActive = 0;
    end
    function selected = selectedLever(id)
        assert(ismember(id,[1 2]),'Invalid lever ID.');
        selected = settings.activeLevers=="BOTH" || settings.activeLevers=="LEVER"+string(id);
    end
    function appendEvent(trial,lever,ms,elapsed,inTrial,selected,qualifying,phase,number)
        row = table(trial,lever,ms,elapsed,elapsed/1000,mod(ms-originMs,2^32)/1000, ...
            logical(inTrial),logical(selected),logical(qualifying),string(phase),datetime('now'),number, ...
            'VariableNames',pressEvents.Properties.VariableNames);
        pressEvents = [pressEvents;row];
    end
    function appendResult(trial,startMs,endMs,count,activeCount,water,completed,outcome)
        row = table(trial,startMs,endMs,count,activeCount,water,logical(completed),string(outcome),datetime('now'), ...
            'VariableNames',results.Properties.VariableNames);
        results = [results;row];
    end
    function checkpoint()
        session.SerialBytes = bytesReceived; session.SerialLines = linesReceived;
        scope = "IMMEDIATE: session detections; OMISSION: both levers during intervals";
        origin = "First interval onset or first immediate press";
        qualifying = "IMMEDIATE: selected reward-eligible lever; OMISSION: always false";
        if settings.taskMode=="VI"
            scope = "VI: every debounced press of both levers from START to STOP";
            origin = "Onset of VI cycle 1 (START)";
            qualifying = "VI: the one press per cycle that earned the reward (Phase REWARD)";
        end
        pressEventInfo = struct('ProtocolVersion',3,'Transport',"LIVE",'Enabled',true, ...
            'MessagesValid',session.Error=="",'TimestampResolutionMs',1,'DebounceMs',10, ...
            'SessionStartArduinoMs',originMs,'ClockOriginValid',isfinite(originMs), ...
            'CaptureScope',scope,'SessionClockOrigin',origin, ...
            'HostTimeMeaning',"HostReceivedAt is receipt time, not event or video synchronization", ...
            'QualifyingMeaning',qualifying, ...
            'DeviceSolenoidMs',session.DeviceSolenoidMs,'StopAcknowledged',stopAcknowledged);
        payload = struct('results',results,'pressEvents',pressEvents,'pressEventInfo',pressEventInfo, ...
            'session',session,'settings',settings,'sessionStart',session.Start, ...
            'actualSessionEnd',session.End,'stopAcknowledged',stopAcknowledged,'stopReason',session.StopReason);
        if settings.taskMode=="VI"
            payload.viSchedule = viSchedule; payload.viRewards = viRewards;
            payload.viInfo = struct('Schedule',"Back-to-back cycles of viIntervalSec; availability onset uniform in [0, interval) ms; hold to cycle end; one reward per cycle", ...
                'ResultsRows',"One per cycle; WaterDelivered = the cycle's earned reward reached the valve", ...
                'Source',"Manusky et al. 2026, doi:10.3389/fnbeh.2026.1751553; Otis-Lab-MUSC REACHER operant_VI", ...
                'ValveOpensReceived',viValveOpens,'SummaryReceived',viEnded);
        end
        liveDurableSave(matFile,payload);
    end
    function recoverRetainedBatch()
        pending = request("GET_BATCH","BATCH");
        if pending(1)=="BATCH_EMPTY", assert(numel(pending)==1,'Malformed BATCH_EMPTY.'); return; end
        assert(numel(pending)==7,'Malformed retained batch header.');
        h = unsignedValues(pending(2:end));
        assert(h(1)>=1 && h(2)<=1024 && all(ismember(h(4:6),[0 1])),'Invalid retained batch header.');
        if h(6), return; end
        id = string(h(1));
        meta = request("GET_META,"+id,"META"); counts = request("GET_COUNTS,"+id,"COUNTS");
        window = request("GET_WINDOW,"+id,"WINDOW"); context = request("GET_CONTEXT,"+id,"CONTEXT");
        assert(numel(meta)==4 && numel(counts)==5 && numel(window)==4 && numel(context)==5, ...
            'Malformed retained batch metadata.');
        m = unsignedValues(meta(2:end)); c = unsignedValues(counts(2:end));
        w = unsignedValues(window(2:end)); pulse = unsignedValues(context(5));
        assert(all([m(1) c(1) w(1) str2double(context(2))]==h(1)),'Retained batch trial mismatch.');
        words = zeros(h(2),1); first = 1;
        while first<=h(2)
            frame = request("GET_PRESS,"+id+","+string(first),"PRESS_DATA");
            assert(numel(frame)>=4 && numel(frame)<=7,'Malformed retained press page.');
            v = unsignedValues(frame(2:end)); count = numel(v)-2;
            assert(v(1)==h(1) && v(2)==first && count==min(4,h(2)-first+1),'Retained page mismatch.');
            words(first:first+count-1) = v(3:end); first = first+count;
        end
        snapshot = struct('Trial',h(1),'StoredPresses',h(2),'DroppedPresses',h(3), ...
            'Completed',h(4),'WaterDelivered',h(5),'Acknowledged',h(6), ...
            'ArduinoStartMs',m(2),'ArduinoEndMs',m(3),'Lever1Presses',c(2),'Lever2Presses',c(3), ...
            'ActivePresses',c(4),'WindowStartMs',w(2),'WindowEndMs',w(3),'TaskMode',context(3), ...
            'ActiveLevers',context(4),'SolenoidMs',pulse,'PackedPresses',words,'HostReadoutAt',datetime('now'));
        [recoveredResults,recoveredEvents,recoveredInfo] = decodeBufferedLeverTrial(snapshot,snapshot.ArduinoStartMs);
        recoveryFile = fullfile(folder,sprintf('recovered_device_trial_%d.mat',h(1)));
        payload = struct('snapshot',snapshot,'results',recoveredResults,'pressEvents',recoveredEvents, ...
            'pressEventInfo',recoveredInfo,'Provenance',"Retained board RAM; prior subject/session unknown");
        liveDurableSave(recoveryFile,payload);
        request("ACK_BATCH,"+id,"ACK_BATCH",["ACK_BATCH",id]);
        session.RecoveredFiles(end+1,1) = string(recoveryFile);
        emit("Recovered retained device trial to "+string(recoveryFile));
    end
end

function [c,control] = liveSettings(c)
control = struct('ShouldStopFcn',[],'StatusFcn',[]);
for name = ["ShouldStopFcn","StatusFcn"]
    if isfield(c,name)
        value = c.(name); assert(isempty(value) || isa(value,'function_handle'),'Invalid GUI callback.');
        control.(name) = value; c = rmfield(c,name);
    end
end
c.taskMode = string(c.taskMode); c.activeLevers = upper(strtrim(string(c.activeLevers)));
assert(ismember(c.taskMode,["IMMEDIATE","OMISSION","VI"]),'Live runner supports IMMEDIATE, OMISSION and VI.');
assert(isscalar(c.activeLevers) && ismember(c.activeLevers,["BOTH","LEVER1","LEVER2"]),'Invalid active levers.');
assert(c.saveResults,'Live sessions require saveResults=true.');
assert(c.baudRate==115200,'Unified firmware uses 115200 baud.');
for name = ["sessionMinutes","readyTimeout","ackTimeout"]
    validateattributes(c.(name),{'numeric'},{'scalar','finite','positive'});
end
if ~isfield(c,'maxWaterDeliveries'), c.maxWaterDeliveries = Inf; end
if ~isfield(c,'maxPresses'), c.maxPresses = Inf; end
for name = ["maxWaterDeliveries","maxPresses"]
    value = c.(name); validateattributes(value,{'numeric'},{'scalar','positive'});
    assert(~isnan(value) && (isinf(value) || value==fix(value)),'Invalid count cap.');
end
assert(~isempty(regexp(char(c.outFileBase),'^[A-Za-z0-9_-]+$','once')),'Invalid output file base.');
assert(~isempty(regexp(char(c.mouseID),'^[A-Za-z0-9_-]+$','once')),'Invalid mouse ID.');
if c.taskMode=="OMISSION"
    durationMs = round(60000*c.sessionMinutes);
    assert(durationMs>=1 && durationMs<=2^31-1, ...
        'Omission final time limit must be at least 1 ms and at most 2147483647 ms.');
    assert(isinf(c.maxWaterDeliveries) || c.maxWaterDeliveries<=2^32-1, ...
        'Omission reward limit must fit an unsigned 32-bit count, or use Inf.');
    c.sessionMinutes = durationMs/60000;
    validateattributes(c.omissionIntervalSec,{'numeric'},{'scalar','finite','>=',0.001,'<=',3600});
    for name = ["resetDelaySec","interTrialDelaySec"]
        validateattributes(c.(name),{'numeric'},{'scalar','finite','>=',0,'<=',3600});
    end
    validateattributes(c.buzzerSeconds,{'numeric'},{'scalar','finite','>=',0,'<=',c.omissionIntervalSec});
    validateattributes(c.buzzerFrequencyHz,{'numeric'},{'scalar','integer','>=',31,'<=',20000});
    for name = ["omissionIntervalSec","resetDelaySec","interTrialDelaySec","buzzerSeconds"]
        c.(name) = round(1000*c.(name))/1000;
    end
end
if c.taskMode=="VI"
    validateattributes(c.viIntervalSec,{'numeric'},{'scalar','finite','>=',1,'<=',3600});
    validateattributes(c.viToneSeconds,{'numeric'},{'scalar','finite','>=',0,'<=',c.viIntervalSec});
    validateattributes(c.viToneFrequencyHz,{'numeric'},{'scalar','integer','>=',31,'<=',20000});
    validateattributes(c.viRewardDelaySec,{'numeric'},{'scalar','finite','>=',0,'<=',c.viIntervalSec});
    validateattributes(c.viTimeoutSec,{'numeric'},{'scalar','finite','>=',0,'<=',3600});
    for name = ["viIntervalSec","viToneSeconds","viRewardDelaySec","viTimeoutSec"]
        c.(name) = round(1000*c.(name))/1000;
    end
    if ~isfield(c,'randomSeed'), c.randomSeed = []; end
    if isempty(c.randomSeed)
        old = rng; rng('shuffle'); c.sessionRandomSeed = randi(2147483646); rng(old);
    else
        validateattributes(c.randomSeed,{'numeric'},{'scalar','integer','>=',1,'<=',2147483646});
        c.sessionRandomSeed = double(c.randomSeed);
    end
end
if c.recordVideo || c.showVideoPreview
    validateattributes(c.videoDevice,{'numeric'},{'scalar','integer','positive'});
    validateattributes(c.savedVideoFrameRate,{'numeric'},{'scalar','finite','positive'});
end
end
function t = emptyViSchedule()
t = table(zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),NaT(0,1),'VariableNames', ...
    {'Cycle','ArduinoStartMs','AvailableOffsetMs','AvailableArduinoMs','SessionTimeSeconds','HostReceivedAt'});
end
function t = emptyViRewards()
t = table(zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),false(0,1),NaT(0,1), ...
    'VariableNames',{'RewardNumber','PressNumber','Cycle','PressArduinoMs','ValveOpenArduinoMs', ...
    'PressToValveMs','Delivered','HostReceivedAt'});
end
function t = emptyLiveResults()
t = table(zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1), ...
    false(0,1),strings(0,1),NaT(0,1),'VariableNames', ...
    {'Trial','ArduinoStartMs','ArduinoEndMs','PressCount','ActivePresses','WaterDelivered','Completed','Outcome','HostReadoutAt'});
end
function t = emptyLiveEvents()
t = table(zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1),zeros(0,1), ...
    false(0,1),false(0,1),false(0,1),strings(0,1),NaT(0,1),zeros(0,1),'VariableNames', ...
    {'Trial','LeverID','ArduinoMs','TrialElapsedMs','TrialTimeSeconds','SessionTimeSeconds', ...
    'InTrial','SelectedLever','Qualifying','Phase','HostReceivedAt','PressNumber'});
end
function values = unsignedValues(tokens)
values = str2double(tokens(:));
assert(all(isfinite(values)) && all(values>=0) && all(values==fix(values)) && all(values<2^32), ...
    'Invalid numeric protocol fields.');
end
function controllerError(tokens)
if tokens(1)=="ERROR", error('LeverLive:Controller','Arduino: %s',join(tokens,",")); end
if tokens(1)=="READY", error('LeverLive:Reset','Arduino reset during the session.'); end
end
function liveDurableSave(filename,payload)
pending = string(filename)+".pending.mat"; save(pending,'-struct','payload','-v7');
[ok,message] = movefile(pending,filename,'f'); assert(ok,'Cannot finalize checkpoint: %s',message);
end
function releaseLiveResources(resources,recordVideo)
s = resources('Serial'); resources('Serial') = [];
if ~isempty(s)
    if ~resources('StopAcknowledged'), try writeline(s,"STOP"); catch, end; end
    try delete(s); catch, end
end
vid = resources('Video'); resources('Video') = [];
if ~isempty(vid)
    try closepreview(vid); catch, end
    try
        stop(vid); drainClock = tic;
        while recordVideo && vid.DiskLoggerFrameCount<vid.FramesAcquired && toc(drainClock)<15
            pause(0.05);
        end
    catch
    end
    try delete(vid); catch, end
end
writer = resources('Writer'); resources('Writer') = [];
if ~isempty(writer), try close(writer); catch, end; end
fid = resources('SerialLog'); resources('SerialLog') = -1;
if fid>=0, try fclose(fid); catch, end; end
end

