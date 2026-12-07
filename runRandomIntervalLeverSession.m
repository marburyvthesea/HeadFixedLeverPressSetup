%% runRandomIntervalLeverSession.m
% RANDOM-INTERVAL (RI) SCHEDULE WITH A TRIAL-ONSET BUZZER
% Uses this branch's shared leverTaskControllerWindow.ino (task RI) and the
% trial-buffered runner; it replaces the earlier standalone script that needed
% leverTaskControllerRI.ino. Click through USER SETTINGS, VIDEO SETTINGS, RUN SESSION.
%
% Each trial starts with a buzzer. The firmware draws the arming latency from
% an exponential distribution with mean riMeanIntervalSeconds, truncated at
% trialSeconds. Arming is SILENT. The first fresh press of the selected lever
% at or after arming delivers water IMMEDIATELY and ends the trial. Presses
% before arming have no programmed consequence and do NOT reset the timer.
% Once armed, availability persists until trial end (no limited hold).
% A trial that reaches trialSeconds unharvested ends with no reward.
%
% Because the exponential is memoryless, the momentary probability of arming
% is constant throughout the trial: the buzzer marks the start of an interval
% without making its end predictable. Truncation at trialSeconds is the only
% departure from a flat hazard, so keep trialSeconds >= 4x the mean.
%
% In-trial press times of both levers are buffered on the board and read out
% after each trial; between-trial presses are ignored and not timestamped.
% WaterDelivered is a valve command, not measured water flow.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("RI");
settings.portName = "COM4";          % <-- change to your Arduino's port
settings.sessionMinutes = 40;        % total session duration (minutes)
settings.activeLevers = "LEVER2";    % "BOTH", "LEVER1", or "LEVER2"
settings.riMeanIntervalSeconds = 30; % RI mean: 15 for early training, then 30, then 60
settings.trialSeconds = 120;         % Maximum trial duration = truncation point; keep >= 4x the mean
settings.randomSeed = [];            % [] chooses/saves a new seed; integer repeats a schedule
settings.maxWaterDeliveries = 100;   % Inf disables reward cap; session time limit still applies
settings.interTrialSeconds = 1;      % Pause AFTER reward completion (or an unrewarded trial)
settings.buzzerSeconds = 0.5;        % Tone at trial start
settings.buzzerFrequencyHz = 4000;
settings.outFileBase = "m4850_RI_30";
settings.saveResults = true;         % Required: data is checkpointed before the board is acknowledged

%% ===================== VIDEO SETTINGS =====================
settings.videoFolder = "D:\Data\JJM\HeadFixedLeverPress";
settings.mouseID = "m4850_RI_30";
settings.recordVideo = true;        % false runs the task without the camera
settings.showVideoPreview = true;   % Independent of recording
settings.videoAdaptor = "winvideo";
settings.videoDevice = 1;
settings.videoFormat = "Y800_640x480";
settings.cameraFrameRate = "120.0005";
settings.savedVideoFrameRate = 113;

%% ===================== RUN SESSION =====================
% results adds ArmOffsetMs, ScheduleArmed, HarvestOffsetMs, CollectionLatencyMs
% (arming -> reinforced press, NaN when unrewarded) and pre/post-arming press
% counts. pressEvents holds every in-trial press with Phase PREARM or ARMED.
[results,pressEvents,session] = runLeverTaskSession(settings);
if height(results)>0
    fprintf('Trials %d, rewards %d, never armed %d, median collection latency %.2f s, presses before arming %d of %d.\n', ...
        height(results),sum(results.WaterDelivered),sum(~results.ScheduleArmed), ...
        median(results.CollectionLatencyMs,'omitnan')/1000,sum(results.PreArmPresses),sum(results.PressCount));
end
