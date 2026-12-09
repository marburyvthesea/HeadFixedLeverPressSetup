function test_live_runner
% MATLAB-only actual-runner checks; no Arduino, camera, or physical port access.
runCase("IMMEDIATE",false,false);
runCase("OMISSION",false,false);
runCase("IMMEDIATE",true,false);
runCase("IMMEDIATE",false,true);
fprintf('Live runner event, recovery, cancellation and persistence checks passed.\n');
end
function runCase(mode,retained,cancel)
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
    'resetDelaySec',0,'interTrialDelaySec',0,'buzzerSeconds',0,'buzzerFrequencyHz',4000);
if mode=="OMISSION", c.maxWaterDeliveries = 1; end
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
if ~cancel
    assert(contains(string(fileread(fullfile(session.OutputFolder,'serial.log'))), ...
        "E (254792) TUSB:BCD: Unknown Condition"),'Bridge diagnostic must remain in the serial log.');
end
if retained
    assert(LEVER_LIVE_TEST_LOG.RecoveryAcknowledged && numel(session.RecoveredFiles)==1);
    commands = LEVER_LIVE_TEST_LOG.Commands;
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
