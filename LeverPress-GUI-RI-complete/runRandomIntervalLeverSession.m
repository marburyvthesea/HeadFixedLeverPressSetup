%% Random interval: a trial-start buzzer, silent arming, immediate press reward.
% Upload the included unified leverTaskControllerWindow.ino once. It also runs
% every other GUI/standalone task; no separate RI sketch is needed.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
%
% Arming waits are exponential: the conditional probability of arming in the
% next moment stays constant while the trial is running. A wait beyond the
% trial cap never arms; the cap does not force arming. This is censoring, not
% redrawing from a bounded distribution. Arming has no additional cue.
% The first fresh selected-lever press at or after arming opens water at once
% and ends the trial. Early and inactive presses never reset the wait.
% A trial reaching its cap without collection ends with no reward.
% Both levers' in-trial detections are buffered; intertrial presses are not.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("RI");
settings.portName = "COM4";
settings.sessionMinutes = 40;
settings.activeLevers = "LEVER2";    % "LEVER1", "LEVER2", or "BOTH"
settings.riMeanIntervalSeconds = 15; % Exponential mean; rate = 1/mean per second
settings.trialSeconds = 90;         % Trial cap; 6x mean leaves ~0.25% never armed
settings.randomSeed = [];          % [] chooses/saves a new seed; integer repeats draws
settings.maxWaterDeliveries = 100;  % Inf disables reward cap; time limit still applies
settings.interTrialSeconds = 1;    % Pause after pulse completion or unrewarded trial
settings.buzzerSeconds = 0.5;
settings.buzzerFrequencyHz = 4000;
settings.outFileBase = "RI15_session";
settings.saveResults = true;        % Required: durable MAT checkpoint before ACK

%% ===================== VIDEO SETTINGS =====================
settings.videoFolder = string(pwd); % Change to the rig's output folder
settings.mouseID = "test";
settings.recordVideo = false;
settings.showVideoPreview = false; % Independent of recording
settings.videoAdaptor = "winvideo";
settings.videoDevice = 1;
settings.videoFormat = "Y800_640x480";
settings.cameraFrameRate = "120.0005";
settings.savedVideoFrameRate = 113;

%% ===================== RUN SESSION =====================
% results includes ArmOffsetMs, ScheduleArmed, HarvestOffsetMs,
% CollectionLatencyMs and pre/post-arming press counts. pressEvents contains
% each in-trial detection with PREARM/ARMED phase and Arduino timestamps.
[results,pressEvents,session] = runLeverTaskSession(settings);
if height(results)>0
    fprintf('Trials %d; rewards %d; never armed %d; median collection latency %.2f s.\n', ...
        height(results),sum(results.WaterDelivered),sum(~results.ScheduleArmed), ...
        median(results.CollectionLatencyMs,'omitnan')/1000);
end
