function test_buffered_runner
% Run actual session helper against a temporary serialport factory; no hardware.
% MATLAB only: addpath('tests'); test_buffered_runner
% The factory is materialized in a temporary directory, never placed on the
% repository MATLAB path, so adding tests to the path cannot shadow serialport.
    checkRun("","");
    checkRun("GET_COUNTS","");
    checkRun("","AFTER_START");
    checkRun("","BEFORE_START");
    checkRun("","",leverWindowPreset("VI60",15));
    checkRun("","",leverWindowPreset("VI80",15));
    checkRun("","",leverWindowPreset("VI60",1.001));
    stale = leverWindowPreset("VI60",15); stale.windowPreset = "VI80";
    checkRun("","",stale);
    checkRun("","",[],"RI");
    checkRun("GET_COUNTS","",[],"RI");
    checkRun("","AFTER_START",[],"RI");
    checkRun("","BEFORE_START",[],"RI");
    checkRun("","",[],"RI",true);
    checkRun("OLD_RI","",[],"RI");
    checkRun("","",[],"CRF");
    checkRun("GET_COUNTS","",[],"CRF");
    checkRun("","AFTER_START",[],"CRF");
    checkRun("","BEFORE_START",[],"CRF");
    checkRun("","WAIT_STOP",[],"CRF");
    checkRun("","TIME_LIMIT",[],"CRF");
    checkRun("","",[],"CRF",true);
    checkRun("OLD_CRF","",[],"CRF");
    checkRun("INVALID_TIME_SMALL","",[],"CRF");
    checkRun("INVALID_TIME_LARGE","",[],"CRF");
    fprintf('Actual buffered runner accumulation/checkpoint/error-cleanup checks passed.\n');
end
function checkRun(failureCommand,stopAt,windowCase,mode,retained)
    if nargin<3, windowCase = []; end
    if nargin<4, mode = "TRIAL"; end
    if nargin<5, retained = false; end
    global LEVER_BATCH_TEST_CONTROLLER LEVER_BATCH_TEST_LOG
    root = fileparts(fileparts(mfilename('fullpath')));
    fixture = tempname; mkdir(fixture);
    output = fullfile(fixture,'output'); mkdir(output);
    oldPath = path;
    restore = onCleanup(@() releaseFixture(oldPath,fixture));
    factory = fullfile(fixture,'serialport.m');
    fid = fopen(factory,'w'); assert(fid>=0);
    fprintf(fid,'%s\n', ...
        'function object = serialport(port,varargin)', ...
        'global LEVER_BATCH_TEST_CONTROLLER', ...
        'assert(string(port)=="MOCK_PORT","Test factory refuses physical ports.");', ...
        'object = LEVER_BATCH_TEST_CONTROLLER;', ...
        'end');
    fclose(fid);
    addpath(root); addpath(fullfile(root,'tests')); addpath(fixture,'-begin');
    clear serialport
    assert(strcmp(which('serialport'),factory),'Temporary mock factory did not take precedence.');
    LEVER_BATCH_TEST_LOG = struct('Commands',strings(0,1),'StopCommands',0, ...
        'SerialDeleted',false,'CheckpointTrials',zeros(0,1),'CheckpointRows',zeros(0,1), ...
        'CheckpointPressRows',zeros(0,1),'AcknowledgedTrials',zeros(0,1));
    retainedMode = "RI";
    if mode=="CRF", retainedMode = "CRF"; end
    LEVER_BATCH_TEST_CONTROLLER = MockBufferedController(output,failureCommand,retained,retainedMode);
    if failureCommand=="OLD_RI", LEVER_BATCH_TEST_CONTROLLER.SupportsRi = false; end
    if failureCommand=="OLD_CRF", LEVER_BATCH_TEST_CONTROLLER.SupportsCrf = false; end
    settings = struct('taskMode',mode,'portName',"MOCK_PORT",'baudRate',115200, ...
        'sessionMinutes',1,'readyTimeout',2,'ackTimeout',1,'serialStallGraceSeconds',1, ...
        'saveResults',true,'outFileBase',"test",'activeLevers',"LEVER2", ...
        'trialSeconds',1,'interTrialSeconds',0,'buzzerSeconds',0,'buzzerFrequencyHz',4000, ...
        'videoFolder',string(output),'mouseID',"mock",'recordVideo',false, ...
        'showVideoPreview',false,'videoAdaptor',"unused",'videoDevice',1, ...
        'videoFormat',"unused",'cameraFrameRate',"",'savedVideoFrameRate',113, ...
        'maxWaterDeliveries',2,'riMeanIntervalSeconds',0.5,'randomSeed',5);
    if mode=="CRF"
        % Hidden timed-task values must not impose a deadline on a CRF wait.
        settings.trialSeconds = 0.001; settings.serialStallGraceSeconds = 0.01;
        LEVER_BATCH_TEST_CONTROLLER.DelayBatchSeconds = 0.5;
        if ismember(stopAt,["WAIT_STOP","TIME_LIMIT"]), LEVER_BATCH_TEST_CONTROLLER.WaitForPress = true; end
        if stopAt=="TIME_LIMIT", settings.sessionMinutes = 0.006; end
        if failureCommand=="INVALID_TIME_SMALL", settings.sessionMinutes = 0.1/60000; end
        if failureCommand=="INVALID_TIME_LARGE", settings.sessionMinutes = 2^31/60000; end
    end
    if ~isempty(windowCase)
        settings.taskMode = "WINDOW"; settings.activeLevers = "LEVER1";
        settings.trialSeconds = windowCase.trialSeconds;
        settings.windowStartRangeSeconds = windowCase.windowStartRangeSeconds;
        settings.activeWindowLengthRangeSeconds = windowCase.activeWindowLengthRangeSeconds;
        settings.windowPreset = windowCase.windowPreset; settings.randomSeed = 1;
    end
    requestedStop = false; waitingClock = [];
    settings.ShouldStopFcn = @shouldStop;
    settings.StatusFcn = @recordStatus;
    lastwarn('');
    if startsWith(failureCommand,"INVALID_")
        failedValidation = false;
        try
            evalc('runBufferedLeverSession(settings);');
        catch
            failedValidation = true;
        end
        assert(failedValidation,'Invalid CRF duration must fail validation.');
        assert(isempty(LEVER_BATCH_TEST_LOG.Commands),'Validate the CRF clock bound before opening a port.');
        return;
    end
    transcript = evalc('[results,events,session] = runBufferedLeverSession(settings);');
    [warningText,~] = lastwarn;
    forbidden = ["already-destroyed","already destroyed", ...
        "error while executing handle class delete method", "error while executing cleanup"];
    assert(~any(contains(lower(string(transcript)),forbidden)), ...
        'Cleanup accessed an already-destroyed workspace.');
    assert(~any(contains(lower(string(warningText)),forbidden)));
    assert(LEVER_BATCH_TEST_LOG.SerialDeleted,'Session serial object was not released.');
    assert(LEVER_BATCH_TEST_LOG.StopCommands>=1,'Session did not connect stopped.');
    saved = load(session.MatFile);
    assert(~isfield(saved.settings,'ShouldStopFcn') && ~isfield(saved.settings,'StatusFcn'));
    assert(~isfield(saved.session.Settings,'ShouldStopFcn') && ~isfield(saved.session.Settings,'StatusFcn'));
    if retained
        assert(numel(session.RecoveredFiles)==1);
        commands = LEVER_BATCH_TEST_LOG.Commands;
        assert(find(commands=="ACK_BATCH,9",1)<find(commands=="SET_TASK,"+mode,1), ...
            'Retained data must be saved and ACKed before task reconfiguration.');
    end
    if ~isempty(windowCase)
        expectedPreset = windowCase.windowPreset;
        canonical = leverWindowPreset(expectedPreset,windowCase.trialSeconds);
        if ~isequal(canonical.windowStartRangeSeconds,windowCase.windowStartRangeSeconds) || ...
                ~isequal(canonical.activeWindowLengthRangeSeconds,windowCase.activeWindowLengthRangeSeconds)
            expectedPreset = "Custom";
        end
        assert(saved.settings.activeLevers=="LEVER1" && saved.session.Settings.activeLevers=="LEVER1");
        assert(saved.settings.windowPreset==expectedPreset && saved.sessionWindowPreset==expectedPreset);
        assert(isequal(saved.sessionWindowStartRangeSeconds,windowCase.windowStartRangeSeconds));
        assert(isequal(saved.sessionWindowLengthRangeSeconds,windowCase.activeWindowLengthRangeSeconds));
        assert(any(LEVER_BATCH_TEST_LOG.Commands=="SET_ACTIVE,LEVER1"));
        assert(all(saved.results.ActiveLevers=="LEVER1"));
    end
    if stopAt=="BEFORE_START"
        assert(session.StopReason=="User stop" && strlength(session.Error)==0);
        assert(~any(LEVER_BATCH_TEST_LOG.Commands=="START") && isempty(results));
        assert(isempty(LEVER_BATCH_TEST_LOG.AcknowledgedTrials));
    elseif ismember(stopAt,["WAIT_STOP","TIME_LIMIT"])
        if stopAt=="WAIT_STOP", expectedReason = "User stop"; else, expectedReason = "Session time limit"; end
        assert(session.StopReason==expectedReason && strlength(session.Error)==0);
        assert(height(results)==1 && height(events)==0);
        assert(~results.Completed && results.WaterDelivered==0);
        assert(saved.stopAcknowledged && session.StopAcknowledged);
        assert(isequal(LEVER_BATCH_TEST_LOG.AcknowledgedTrials,1));
        assert(~any(startsWith(LEVER_BATCH_TEST_LOG.Commands,"CONTINUE")));
    elseif stopAt=="AFTER_START"
        assert(session.StopReason=="User stop" && strlength(session.Error)==0);
        assert(height(results)==1 && height(events)==2);
        assert(isequal(LEVER_BATCH_TEST_LOG.AcknowledgedTrials,1));
        assert(~any(startsWith(LEVER_BATCH_TEST_LOG.Commands,"CONTINUE")));
    elseif ismember(failureCommand,["OLD_RI","OLD_CRF"])
        assert(contains(lower(session.Error),"upload") && contains(session.Error,"leverTaskControllerWindow.ino"));
        assert(~any(LEVER_BATCH_TEST_LOG.Commands=="START") && isempty(results));
        assert(isempty(LEVER_BATCH_TEST_LOG.AcknowledgedTrials));
    elseif failureCommand==""
        assert(strlength(session.Error)==0,'Actual runner failed: %s',session.Error);
        assert(height(results)==2 && height(events)==4);
        assert(isequal(LEVER_BATCH_TEST_LOG.AcknowledgedTrials,[1;2]));
        assert(isequal(LEVER_BATCH_TEST_LOG.CheckpointRows,[1;2]));
        assert(isequal(LEVER_BATCH_TEST_LOG.CheckpointPressRows,[2;4]));
        assert(numel(saved.trialBatches)==2 && numel(saved.trialInfo)==2);
        assert(saved.stopAcknowledged && saved.session.StopAcknowledged);
        assert(contains(string(fileread(fullfile(session.OutputFolder,'serial.log'))), ...
            "E (254792) TUSB:BCD: Unknown Condition"),'Bridge diagnostic must remain in the serial log.');
        if mode=="RI"
            commands = LEVER_BATCH_TEST_LOG.Commands;
            assert(find(commands=="SET_TRIAL,1000,0,0,4000",1)<find(commands=="SET_RI,500,5",1));
            assert(find(commands=="SET_RI,500,5",1)<find(commands=="SET_PRESS_LOG,BATCH",1));
            assert(session.TaskMode=="RI" && session.Settings.sessionRandomSeed==5);
            assert(isequal(results.ArmOffsetMs,[50;50]) && all(results.ScheduleArmed));
            assert(isequal(results.HarvestOffsetMs,[100;100]) && isequal(results.CollectionLatencyMs,[50;50]));
            assert(isequal(results.PreArmPresses,[1;1]) && isequal(results.WaterDelivered,[1;1]));
            assert(isequal(results.ArduinoEndMs-results.ArduinoStartMs,[100;100]));
            assert(isequal(events.Phase,["PREARM";"ARMED";"PREARM";"ARMED"]));
            assert(isequal(events.Qualifying,[false;true;false;true]));
            assert(saved.sessionRiMeanIntervalSeconds==0.5 && saved.sessionRandomSeed==5);
            assert(abs(saved.sessionExpectedUnarmedFraction-exp(-2))<1e-12);
        elseif mode=="CRF"
            commands = LEVER_BATCH_TEST_LOG.Commands;
            assert(any(commands=="SET_CRF,0,0,4000"));
            assert(find(commands=="SET_CRF,0,0,4000",1)<find(commands=="SET_PRESS_LOG,BATCH",1));
            assert(~any(startsWith(commands,"SET_TRIAL,")) && ~any(startsWith(commands,"SET_RI,")));
            assert(session.TaskMode=="CRF" && session.DeviceSolenoidMs==250);
            assert(all(results.ArmedFromOnset) && ~ismember('ArmOffsetMs',results.Properties.VariableNames));
            assert(isequal(results.HarvestOffsetMs,[100;100]) && isequal(results.CollectionLatencyMs,[100;100]));
            assert(isequal(results.WindowStartMs,[0;0]) && isequal(results.WindowEndMs,[0;0]));
            assert(isequal(results.ArduinoEndMs-results.ArduinoStartMs,[100;100]));
            assert(all(events.Phase=="ARMED") && isequal(events.Qualifying,[false;true;false;true]));
            assert(sum(results.WaterDelivered)==2 && session.StopReason=="Water delivery cap");
            assert(~isfield(saved,'sessionRiMeanIntervalSeconds') && ~isfield(saved,'sessionRandomSeed'));
        end
        fprintf('Two-trial actual-runner test passed (%s).\n',settings.taskMode);
    else
        assert(contains(session.Error,"INJECTED_READOUT_FAILURE"),'Injected error was not preserved.');
        assert(isempty(LEVER_BATCH_TEST_LOG.AcknowledgedTrials), ...
            'Malformed/partial trial data was acknowledged.');
        assert(~any(startsWith(LEVER_BATCH_TEST_LOG.Commands,"CONTINUE")), ...
            'Runner continued after a failed readout.');
        fprintf('Injected partial-readout/no-ACK/cleanup test passed.\n');
    end
    function yes = shouldStop()
        yes = requestedStop;
        if stopAt=="WAIT_STOP" && ~isempty(waitingClock), yes = toc(waitingClock)>=0.4; end
    end
    function recordStatus(message)
        if stopAt=="BEFORE_START" && startsWith(message,"Connecting")
            requestedStop = true;
        elseif stopAt=="AFTER_START" && startsWith(message,"Trial 1: recording")
            requestedStop = true;
        elseif stopAt=="WAIT_STOP" && startsWith(message,"Trial 1: recording") && isempty(waitingClock)
            waitingClock = tic;
        end
    end
end
function releaseFixture(oldPath,fixture)
    global LEVER_BATCH_TEST_CONTROLLER LEVER_BATCH_TEST_LOG
    try
        if ~isempty(LEVER_BATCH_TEST_CONTROLLER) && isvalid(LEVER_BATCH_TEST_CONTROLLER)
            delete(LEVER_BATCH_TEST_CONTROLLER);
        end
    catch
    end
    LEVER_BATCH_TEST_CONTROLLER = [];
    LEVER_BATCH_TEST_LOG = [];
    path(oldPath); clear serialport
    if isfolder(fixture), rmdir(fixture,'s'); end
end
