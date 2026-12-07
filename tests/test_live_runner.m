function test_live_runner
% MATLAB-only actual-runner checks; no Arduino, camera, or physical port access.
runCase("IMMEDIATE",false,false);
runCase("OMISSION",false,false);
runCase("IMMEDIATE",true,false);
runCase("IMMEDIATE",false,true);
runCase("VI",false,false);
runCase("VI",true,false);
runCase("VI",false,true);
runOldFirmwareCase();
fprintf('Live runner event, VI schedule, recovery, cancellation and persistence checks passed.\n');
end
function runOldFirmwareCase()
% A sketch without the VI task must stop setup with an explicit instruction.
global LEVER_LIVE_TEST_CONTROLLER LEVER_LIVE_TEST_LOG
[c,restore] = prepareFixture("VI",false); %#ok<ASGLU>
LEVER_LIVE_TEST_CONTROLLER.SupportsVi = false;
c.ShouldStopFcn = @() false; c.StatusFcn = @(message) assert(isstring(message));
evalc('[results,events,session] = runLiveLeverSession(c);');
assert(contains(session.Error,"Upload the updated leverTaskControllerWindow.ino"));
assert(~any(LEVER_LIVE_TEST_LOG.Commands=="START") && height(results)==0 && height(events)==0);
end
function runCase(mode,retained,cancel)
global LEVER_LIVE_TEST_LOG
[c,restore] = prepareFixture(mode,retained); %#ok<ASGLU>
c.ShouldStopFcn = @() cancel; c.StatusFcn = @(message) assert(isstring(message));
lastwarn('');
transcript = evalc('[results,events,session] = runLiveLeverSession(c);');
assert(~contains(lower(string(transcript)),"already-destroyed"));
assert(session.Error=="",'Actual live runner failed: %s',session.Error);
assert(LEVER_LIVE_TEST_LOG.Deleted && session.StopAcknowledged);
assert(~isfield(session.Settings,'ShouldStopFcn') && ~isfield(session.Settings,'StatusFcn'));
saved = load(session.MatFile);
assert(~isfield(saved.settings,'ShouldStopFcn') && ~isfield(saved.settings,'StatusFcn'));
if cancel
    assert(session.StopReason=="User requested stop");
    assert(~any(LEVER_LIVE_TEST_LOG.Commands=="START"));
    assert(height(results)==0 && height(events)==0);
elseif mode=="VI"
    commands = LEVER_LIVE_TEST_LOG.Commands;
    assert(any(commands=="SET_VI,2000,500,8000,300,0,5") && any(commands=="SET_PRESS_LOG,OFF"));
    assert(find(commands=="SET_VI,2000,500,8000,300,0,5",1)<find(commands=="START",1));
    assert(session.StopReason=="Water delivery cap" && session.Settings.sessionRandomSeed==5);
    % One row per cycle; cycle 2 had no presses, cycle 5 was cut short by STOP
    % and its earned reward was cancelled before the valve opened.
    assert(isequal(results.Trial,(1:5)') && isequal(results.Outcome,["EARNED";"MISSED";"EARNED";"EARNED";"EARNED"]));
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
    assert(isfile(fullfile(session.OutputFolder,"test_vi_cycles.csv")));
    assert(isfile(fullfile(session.OutputFolder,"test_vi_rewards.csv")));
elseif mode=="IMMEDIATE"
    assert(height(results)==3 && height(events)==3 && sum(results.WaterDelivered)==2);
    assert(isequal(events.ArduinoMs,[1000;1100;1200]));
    assert(isequal(events.LeverID,[2;1;2]) && all(events.Trial==0) && ~any(events.InTrial));
    assert(isequal(events.SelectedLever,[true;false;true]));
    assert(isequal(events.SessionTimeSeconds,[0;0.1;0.2]));
else
    assert(height(results)==2 && height(events)==3);
    assert(isequal(results.Outcome,["RESET";"REWARD"]));
    assert(isequal(results.PressCount,[2;1]) && isequal(results.WaterDelivered,[0;1]));
    assert(isequal(events.ArduinoMs,[1100;1200;2100]));
    assert(all(events.InTrial) && ~any(events.Qualifying));
    assert(isequal(events.SelectedLever,[false;true;false]));
end
if retained
    assert(LEVER_LIVE_TEST_LOG.RecoveryAcknowledged && numel(session.RecoveredFiles)==1);
    commands = LEVER_LIVE_TEST_LOG.Commands;
    assert(find(commands=="ACK_BATCH,9",1)<find(commands=="SET_TASK,"+mode,1));
end
end
function [c,restore] = prepareFixture(mode,retained)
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
LEVER_LIVE_TEST_CONTROLLER = MockLiveController(output,retained);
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
