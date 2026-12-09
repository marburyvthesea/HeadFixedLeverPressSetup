function test_buffered_decoder
% MATLAB-only data checks; no board, camera or toolbox required.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; restore = onCleanup(@() path(oldPath)); addpath(root);
s = snapshot("WINDOW",[0;401;1000;1999]); % L1@0, L2@200, L1@500, L2@999
s.WindowStartMs = 200; s.WindowEndMs = 500;
s.Lever1Presses = 2; s.Lever2Presses = 2; s.ActivePresses = 1; s.WaterDelivered = 1;
[r,e,info] = decodeBufferedLeverTrial(s,1000);
assert(isequal(e.LeverID,[1;2;1;2]));
assert(isequal(e.TrialElapsedMs,[0;200;500;999]));
assert(isequal(e.Phase,["EARLY";"WINDOW";"LATE";"LATE"]));
assert(isequal(e.Qualifying,[false;true;false;false]));
assert(all(isnat([r.TrialStart r.TrialEnd])) && r.Completed && info.EventsComplete);
assert(isequal(e.ArduinoMs,[1000;1200;1500;1999]));
% Maximum retained batch; both levers selected, all in full-trial scope.
words = 2*(0:1023)' + mod((0:1023)',2);
s = snapshot("TRIAL",words); s.ArduinoEndMs = 3000;
s.ActiveLevers = "BOTH"; s.Lever1Presses = 512; s.Lever2Presses = 512;
s.ActivePresses = 1024; s.WaterDelivered = 1;
[r,e,info] = decodeBufferedLeverTrial(s);
assert(height(e)==1024 && all(e.Qualifying) && all(e.InTrial));
assert(r.CapturedPresses==1024 && info.TrialCountsMatch);
% Raw millis wraps; relative event times must remain correct.
s = snapshot("TRIAL",[0;401]); s.ArduinoStartMs = 2^32-50; s.ArduinoEndMs = 950;
s.ActiveLevers = "BOTH"; s.Lever1Presses = 1; s.Lever2Presses = 1;
s.ActivePresses = 2; s.WaterDelivered = 1;
[~,e] = decodeBufferedLeverTrial(s,s.ArduinoStartMs);
assert(isequal(e.ArduinoMs,[2^32-50;150]));
assert(isequal(e.SessionTimeSeconds,[0;0.2]));
% A press-free abort is distinct from a successfully completed trial.
s = snapshot("TRIAL",zeros(0,1)); s.Completed = 0; s.ArduinoEndMs = s.ArduinoStartMs;
[r,e,info] = decodeBufferedLeverTrial(s);
assert(~r.Completed && r.WaterDelivered==0 && height(e)==0 && info.EventsComplete);
% Explicit overflow retains known timestamps and raw device counts.
s = snapshot("TRIAL",2*(0:1023)'); s.ArduinoEndMs = 2024;
s.Completed = 0; s.DroppedPresses = 1; s.ActiveLevers = "LEVER1";
s.Lever1Presses = 1025; s.ActivePresses = 1025;
[r,e,info] = decodeBufferedLeverTrial(s);
assert(height(e)==1024 && r.PressCount==1025 && ~info.EventsComplete && r.DroppedPresses==1);
% Count corruption without a declared loss must not be acknowledged by caller.
s = snapshot("TRIAL",0); s.Lever1Presses = 2;
expectFailure(@() decodeBufferedLeverTrial(s));
% An event at the completed trial deadline is outside the interval.
s = snapshot("TRIAL",2000); s.Lever1Presses = 1;
expectFailure(@() decodeBufferedLeverTrial(s));
% RI: early active press, armed inactive press, then immediate harvest at 700 ms.
s = snapshot("RI",[201;1200;1401]); s.WindowStartMs = 500; s.WindowEndMs = 120000;
s.ArduinoEndMs = 1700; s.Lever1Presses = 1; s.Lever2Presses = 2;
s.ActivePresses = 1; s.WaterDelivered = 1;
[r,e,info] = decodeBufferedLeverTrial(s,1000);
assert(isequal(e.Phase,["PREARM";"ARMED";"ARMED"]) && isequal(e.Qualifying,[false;false;true]));
assert(isequal(e.TrialElapsedMs,[100;600;700]) && isequal(e.SelectedLever,[true;false;true]));
assert(r.ArmOffsetMs==500 && r.ScheduleArmed && r.ArmScheduledWithinTrial);
assert(r.HarvestOffsetMs==700 && r.CollectionLatencyMs==200);
assert(r.PreArmLever1Presses==0 && r.PreArmLever2Presses==1 && r.PreArmPresses==1);
assert(r.PostArmLever1Presses==1 && r.PostArmLever2Presses==1);
assert(r.WaterDelivered==1 && r.Completed && r.WindowStartMs==500 && r.WindowEndMs==120000);
assert(info.EventsComplete && info.TrialCountsMatch);
% Censoring retains never-armed trials rather than forcing an arm at the cap.
s = snapshot("RI",1999); s.WindowStartMs = 1000; s.WindowEndMs = 1000; s.Lever2Presses = 1;
[r,e] = decodeBufferedLeverTrial(s);
assert(isequal(e.Phase,"PREARM") && ~e.Qualifying && ~r.ScheduleArmed && ~r.ArmScheduledWithinTrial);
assert(r.WaterDelivered==0 && isnan(r.HarvestOffsetMs) && isnan(r.CollectionLatencyMs));
assert(r.ArmOffsetMs==1000);
% Armed at 400 ms, no later active press: the trial ends unrewarded at its cap.
s = snapshot("RI",[201;1000]); s.WindowStartMs = 400;
s.Lever1Presses = 1; s.Lever2Presses = 1;
[r,e] = decodeBufferedLeverTrial(s);
assert(isequal(e.Phase,["PREARM";"ARMED"]) && ~any(e.Qualifying));
assert(r.ScheduleArmed && r.ArmScheduledWithinTrial && isnan(r.HarvestOffsetMs));
% Aborted before arming: planned offset is saved, without claiming it armed.
s = snapshot("RI",201); s.WindowStartMs = 500; s.ArduinoEndMs = 1200;
s.Completed = 0; s.Lever2Presses = 1;
[r,e] = decodeBufferedLeverTrial(s);
assert(~r.Completed && ~r.ScheduleArmed && r.ArmScheduledWithinTrial && r.ArmOffsetMs==500);
assert(e.Phase=="PREARM" && ~e.Qualifying && r.WaterDelivered==0);
% Aborted after arming with only an inactive press: armed but never harvested.
s = snapshot("RI",1200); s.WindowStartMs = 500; s.ArduinoEndMs = 1700;
s.Completed = 0; s.Lever1Presses = 1;
[r,e] = decodeBufferedLeverTrial(s);
assert(~r.Completed && r.ScheduleArmed && r.WaterDelivered==0 && isnan(r.HarvestOffsetMs));
assert(e.Phase=="ARMED" && ~e.Qualifying);
% A rewarded RI trial must end at its harvesting press, including millis wrap.
s = snapshot("RI",[201;1200;1401]); s.WindowStartMs = 500; s.WindowEndMs = 120000;
s.ArduinoStartMs = 2^32-500; s.ArduinoEndMs = 200;
s.Lever1Presses = 1; s.Lever2Presses = 2; s.ActivePresses = 1; s.WaterDelivered = 1;
[r,e] = decodeBufferedLeverTrial(s,s.ArduinoStartMs);
assert(r.HarvestOffsetMs==700 && r.CollectionLatencyMs==200);
assert(isequal(e.ArduinoMs,[2^32-400;100;200]));
s.ArduinoEndMs = 300; expectFailure(@() decodeBufferedLeverTrial(s));
% Armed active detections cannot be reported without their immediate reward.
s = snapshot("RI",1401); s.WindowStartMs = 500; s.Lever2Presses = 1;
expectFailure(@() decodeBufferedLeverTrial(s));
% An abort/overflow cannot claim an armed qualifying press that did not deliver.
s = snapshot("RI",1401); s.WindowStartMs = 500; s.ArduinoEndMs = 1700;
s.Completed = 0; s.Lever2Presses = 2; s.ActivePresses = 1; s.DroppedPresses = 1;
expectFailure(@() decodeBufferedLeverTrial(s));
% A harvest before arming or any detection at/after the cap is impossible.
s = snapshot("RI",401); s.WindowStartMs = 500; s.WindowEndMs = 120000;
s.ArduinoEndMs = 1200; s.Lever2Presses = 1; s.ActivePresses = 1; s.WaterDelivered = 1;
expectFailure(@() decodeBufferedLeverTrial(s));
s = snapshot("RI",2000); s.WindowStartMs = 500; s.Completed = 0;
s.ArduinoEndMs = 2001; s.Lever1Presses = 1;
expectFailure(@() decodeBufferedLeverTrial(s));
% At most one armed active press can exist: its detection ends capture.
s = snapshot("RI",[1201;1401]); s.WindowStartMs = 500; s.ArduinoEndMs = 1700;
s.Lever2Presses = 2; s.ActivePresses = 2; s.WaterDelivered = 1;
expectFailure(@() decodeBufferedLeverTrial(s));
fprintf('Buffered press decoder checks passed.\n');
end
function s = snapshot(mode,words)
s = struct('Trial',1,'StoredPresses',numel(words),'DroppedPresses',0, ...
    'Completed',1,'WaterDelivered',0,'Acknowledged',0,'ArduinoStartMs',1000, ...
    'ArduinoEndMs',2000,'Lever1Presses',0,'Lever2Presses',0,'ActivePresses',0, ...
    'WindowStartMs',0,'WindowEndMs',1000,'TaskMode',mode,'ActiveLevers',"LEVER2", ...
    'SolenoidMs',275,'PackedPresses',words,'HostReadoutAt',datetime('now'));
end
function expectFailure(call)
failed = false; try call(); catch, failed = true; end
assert(failed,'Invalid snapshot should fail validation before ACK.');
end
