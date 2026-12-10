function test_live_runner
% MATLAB-only actual-runner checks; no Arduino, camera, or physical port access.
runCase("IMMEDIATE",false,false);
runCase("OMISSION",false,false);
runCase("IMMEDIATE",true,false);
runCase("IMMEDIATE",false,true);
runCase("IMMEDIATE",true,false,"RETAINED_RI");
runCase("IMMEDIATE",true,false,"RETAINED_CRF");
runCase("VI",false,false);
runCase("VI",true,false);
runCase("VI",false,true);
runCase("VI",false,false,"OLD_VI");
runCase("OMISSION",false,false,"REWARD100");
runCase("OMISSION",false,false,"TIME_LIMIT");
runCase("OMISSION",false,false,"UNLIMITED");
runCase("OMISSION",false,false,"OLD_FIRMWARE");
runCase("OMISSION",false,false,"INVALID_REWARD");
runCase("OMISSION",false,false,"INVALID_TIME_SMALL");
runCase("OMISSION",false,false,"INVALID_TIME_LARGE");
fprintf('Live runner events, VI schedule, omission limits, RI/CRF recovery, cancellation and persistence checks passed.\n');
end
function runCase(mode,retained,cancel,scenario)
if nargin<4, scenario = "BASIC"; end
global LEVER_LIVE_TEST_CONTROLLER LEVER_LIVE_TEST_LOG
root = fileparts(fileparts(mfilename('fullpath')));
fixture = tempname; mkdir(fixture); output = fullfile(fixture,'output'); mkdir(output);
oldPath = path; restore = onCleanup(@() cleanupFixture(oldPath,fixture));
factory = fullfile(fixture,'serialport.m');
fid = fopen(factory,'w'); assert(fid>=0);
fprintf(fid,'%s\n','function object = serialport(port,varargin)', ...
    'global LEVER_LIVE_TEST_CONTROLLER', ...
    'assert(string(port)=="MOCK_PORT","Test factory refuses physical ports.");', ...
    'object = LEVER_LIVE_TEST_CONTROLLER;','end'); fclose(fid);
addpath(root); addpath(fullfile(root,'tests')); addpath(fixture,'-begin'); clear serialport
assert(strcmp(which('serialport'),factory),'Physical serial factory must not be used in this test.');
LEVER_LIVE_TEST_LOG = struct('Commands',strings(0,1),'Deleted',false,'RecoveryAcknowledged',false);
mockScenario = scenario;
if scenario=="UNLIMITED", mockScenario = "TIME_LIMIT"; end
LEVER_LIVE_TEST_CONTROLLER = MockLiveController(output,retained,mockScenario);
c = struct('taskMode',mode,'activeLevers',"LEVER2",'saveResults',true,'portName',"MOCK_PORT", ...
    'baudRate',115200,'sessionMinutes',1,'readyTimeout',2,'ackTimeout',1, ...
    'outFileBase',"test",'mouseID',"mock",'videoFolder',string(output), ...
    'recordVideo',false,'showVideoPreview',false,'maxWaterDeliveries',2,'maxPresses',Inf, ...
    'videoDevice',1,'savedVideoFrameRate',113,'omissionIntervalSec',1, ...
    'resetDelaySec',0,'interTrialDelaySec',0,'buzzerSeconds',0,'buzzerFrequencyHz',4000, ...
    'viIntervalSec',2,'viToneSeconds',0.5,'viToneFrequencyHz',8000,'viRewardDelaySec',0.3, ...
    'viTimeoutSec',0,'randomSeed',5);
if mode=="OMISSION", c.maxWaterDeliveries = 1; end
if mode=="VI", c.maxWaterDeliveries = 3; end
if scenario=="REWARD100", c.maxWaterDeliveries = 100; c.sessionMinutes = 5; end
if scenario=="TIME_LIMIT", c.maxWaterDeliveries = 100; end
if scenario=="UNLIMITED", c.maxWaterDeliveries = Inf; end
if ismember(scenario,["TIME_LIMIT","UNLIMITED"]), c.omissionIntervalSec = 60; end
if scenario=="INVALID_REWARD", c.maxWaterDeliveries = 2^32; end
if scenario=="INVALID_TIME_SMALL", c.sessionMinutes = 0.1/60000; end
if scenario=="INVALID_TIME_LARGE", c.sessionMinutes = 2^31/60000; end
c.ShouldStopFcn = @() cancel; c.StatusFcn = @(message) assert(isstring(message));
lastwarn('');
if startsWith(scenario,"INVALID_")
    validationError = [];
    try
        evalc('runLiveLeverSession(c);');
    catch err
        validationError = err;
    end
    assert(~isempty(validationError),'Invalid omission limits must be rejected.');
    assert(isempty(LEVER_LIVE_TEST_LOG.Commands),'Validate limits before opening/configuring a port.');
    return;
end
transcript = evalc('[results,events,session] = runLiveLeverSession(c);');
assert(~contains(lower(string(transcript)),"already-destroyed"));
if ismember(scenario,["OLD_FIRMWARE","OLD_VI"])
    assert(contains(lower(session.Error),"upload") && contains(session.Error,"leverTaskControllerWindow.ino"), ...
        'Unsupported firmware should report the matching unified upload requirement.');
    assert(~any(LEVER_LIVE_TEST_LOG.Commands=="START"),'Unsupported firmware must not start the session.');
    assert(session.StopAcknowledged && LEVER_LIVE_TEST_LOG.Deleted);
    assert(height(results)==0 && height(events)==0);
    return;
end
assert(session.Error=="",'Actual live runner failed: %s',session.Error);
assert(LEVER_LIVE_TEST_LOG.Deleted && session.StopAcknowledged);
assert(~isfield(session.Settings,'ShouldStopFcn') && ~isfield(session.Settings,'StatusFcn'));
saved = load(session.MatFile);
assert(~isfield(saved.settings,'ShouldStopFcn') && ~isfield(saved.settings,'StatusFcn'));
assert(session.DeviceSolenoidMs==250,'The actual controller pulse must be retained in session metadata.');
commands = LEVER_LIVE_TEST_LOG.Commands;
if mode=="OMISSION"
    assert(session.DeviceOmissionLimitsConfigured && saved.session.DeviceOmissionLimitsConfigured);
    rewardLimit = c.maxWaterDeliveries;
    if isinf(rewardLimit), rewardLimit = 0; end
    expected = "SET_OMISSION_LIMITS,"+rewardLimit+","+round(c.sessionMinutes*60000);
    configuredAt = find(commands==expected,1); startedAt = find(commands=="START",1);
    assert(~isempty(configuredAt) && ~isempty(startedAt) && configuredAt<startedAt, ...
        'Both board omission limits must be acknowledged before START.');
else
    assert(~session.DeviceOmissionLimitsConfigured);
    assert(~any(startsWith(commands,"SET_OMISSION_LIMITS,")), ...
        'Other task modes should retain their existing setup protocol.');
end
if cancel
    assert(session.StopReason=="User requested stop");
    assert(~any(LEVER_LIVE_TEST_LOG.Commands=="START"));
    assert(height(results)==0 && height(events)==0);
elseif mode=="IMMEDIATE"
    assert(height(results)==3 && height(events)==3 && sum(results.WaterDelivered)==2);
    assert(isequal(events.ArduinoMs,[1000;1100;1200]));
    assert(isequal(events.LeverID,[2;1;2]) && all(events.Trial==0) && ~any(events.InTrial));
    assert(isequal(events.SelectedLever,[true;false;true]));
    assert(isequal(events.SessionTimeSeconds,[0;0.1;0.2]));
elseif mode=="VI"
    assert(any(commands=="SET_VI,2000,500,8000,300,0,5") && any(commands=="SET_PRESS_LOG,OFF"));
    assert(find(commands=="SET_VI,2000,500,8000,300,0,5",1)<find(commands=="START",1));
    assert(session.StopReason=="Water delivery cap" && session.Settings.sessionRandomSeed==5);
    % Cycle 2 has no presses; STOP cancels cycle 5's pending valve opening.
    assert(isequal(results.Trial,(1:5)'));
    assert(isequal(results.Outcome,["EARNED";"MISSED";"EARNED";"EARNED";"EARNED"]));
    assert(isequal(results.WaterDelivered,[1;0;1;1;0]) && isequal(results.Completed,[true;true;true;true;false]));
    assert(isequal(results.PressCount,[4;0;1;2;2]) && isequal(results.ActivePresses,[3;0;1;2;1]));
    assert(isequal(results.ArduinoStartMs,[1000;3000;5000;7000;9000]));
    assert(isequal(results.ArduinoEndMs,[3000;5000;7000;9000;9282]));
    assert(height(events)==9 && isequal(events.PressNumber,(1:9)'));
    assert(isequal(events.Phase,["EARLY";"UNSELECTED";"REWARD";"LATE";"REWARD";"EARLY";"REWARD";"UNSELECTED";"REWARD"]));
    assert(isequal(events.LeverID,[2;1;2;2;2;2;2;1;2]) && isequal(events.SelectedLever,events.LeverID==2));
    assert(isequal(events.Qualifying,events.Phase=="REWARD") && all(events.InTrial));
    assert(isequal(events.Trial,[1;1;1;1;3;4;4;5;5]));
    assert(isequal(events.ArduinoMs,[1922;2844;2849;2879;6900;7833;7834;9181;9182]));
    assert(isequal(events.TrialElapsedMs,[922;1844;1849;1879;1900;833;834;181;182]));
    assert(abs(events.SessionTimeSeconds(1)-0.922)<1e-9);
    schedule = session.ViSchedule; rewards = session.ViRewards;
    assert(isequal(schedule.Cycle,(1:5)') && isequal(schedule.AvailableOffsetMs,[1844;1828;1696;834;180]));
    assert(isequal(schedule.AvailableArduinoMs,[2844;4828;6696;7834;9180]));
    assert(isequal(rewards.PressNumber,[3;5;7;9]) && isequal(rewards.Delivered,[true;true;true;false]));
    assert(isequal(rewards.ValveOpenArduinoMs(1:3),[3149;7200;8134]) && isnan(rewards.ValveOpenArduinoMs(4)));
    assert(isequal(rewards.PressToValveMs(1:3),[300;300;300]) && isequal(rewards.Cycle,[1;3;4;5]));
    assert(isequal(saved.viRewards.PressNumber,rewards.PressNumber) && height(saved.viSchedule)==5);
    assert(saved.viInfo.SummaryReceived && saved.viInfo.ValveOpensReceived==3);
    assert(sum(results.WaterDelivered)==sum(rewards.Delivered) && sum(rewards.Delivered)==3);
    assert(isfile(fullfile(session.OutputFolder,"test_vi_cycles.csv")));
    assert(isfile(fullfile(session.OutputFolder,"test_vi_rewards.csv")));
elseif scenario=="REWARD100"
    assert(height(results)==205 && height(events)==105);
    assert(sum(results.ActivePresses)==105 && sum(results.WaterDelivered)==100);
    assert(all(results.Outcome(1:105)=="RESET") && ~any(results.WaterDelivered(1:105)));
    assert(all(results.Outcome(106:end)=="REWARD") && all(results.WaterDelivered(106:end)==1));
    assert(all(events.SelectedLever) && all(events.LeverID==2));
    assert(session.StopReason=="Water delivery cap" && session.DeviceStopReason=="Water delivery cap");
    assert(sum(saved.results.WaterDelivered)==100 && height(saved.pressEvents)==105);
elseif ismember(scenario,["TIME_LIMIT","UNLIMITED"])
    assert(height(results)==3 && height(events)==3);
    assert(isequal(results.Outcome,["RESET";"RESET";"ABORT"]) && ~any(results.WaterDelivered));
    assert(isequal(results.Completed,[true;true;false]) && isnan(results.ArduinoEndMs(end)));
    assert(isequal(events.SelectedLever,[true;true;false]));
    assert(session.StopReason=="Session time limit" && session.DeviceStopReason=="Session time limit");
    assert(saved.session.StopReason=="Session time limit" && sum(saved.results.WaterDelivered)==0);
else
    assert(height(results)==2 && height(events)==3);
    assert(isequal(results.Outcome,["RESET";"REWARD"]));
    assert(isequal(results.PressCount,[2;1]) && isequal(results.WaterDelivered,[0;1]));
    assert(isequal(events.ArduinoMs,[1100;1200;2100]));
    assert(all(events.InTrial) && ~any(events.Qualifying));
    assert(isequal(events.SelectedLever,[false;true;false]));
    assert(session.StopReason=="Water delivery cap" && session.DeviceStopReason=="Water delivery cap");
end
if ~cancel
    assert(contains(string(fileread(fullfile(session.OutputFolder,'serial.log'))), ...
        "E (254792) TUSB:BCD: Unknown Condition"),'Bridge diagnostic must remain in the serial log.');
end
if retained
    assert(LEVER_LIVE_TEST_LOG.RecoveryAcknowledged && numel(session.RecoveredFiles)==1);
    assert(find(commands=="ACK_BATCH,9",1)<find(commands=="SET_TASK,"+mode,1));
end
end
function cleanupFixture(oldPath,fixture)
global LEVER_LIVE_TEST_CONTROLLER LEVER_LIVE_TEST_LOG
try
    if ~isempty(LEVER_LIVE_TEST_CONTROLLER) && isvalid(LEVER_LIVE_TEST_CONTROLLER)
        delete(LEVER_LIVE_TEST_CONTROLLER);
    end
catch
end
LEVER_LIVE_TEST_CONTROLLER = []; LEVER_LIVE_TEST_LOG = [];
path(oldPath); clear serialport
if isfolder(fixture), rmdir(fixture,'s'); end
end
