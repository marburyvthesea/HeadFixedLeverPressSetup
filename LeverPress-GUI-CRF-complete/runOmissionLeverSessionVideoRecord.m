%% Omission: earn up to 100 rewards by withholding for 15 seconds each time.
% Each selected-lever press restarts the withholding clock without reward.
% Stop at the earned reward limit or final elapsed time limit, whichever comes
% first. Pulse duration and reward pauses add to the total session duration.
% Both levers' in-interval press times are saved.
% Upload this update's unified leverTaskControllerWindow.ino once; the same
% sketch runs every GUI and standalone task, with no upload between task types.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("OMISSION");
settings.portName = "COM4";
settings.sessionMinutes = 40;        % Final cutoff; presses cannot extend it
settings.activeLevers = "BOTH";     % LEVER1, LEVER2, or BOTH; only these reset withholding
settings.omissionIntervalSec = 15;    % Press-free seconds needed for each reward
settings.resetDelaySec = 0;          % 0 restarts the clock immediately on a press
settings.interTrialDelaySec = 1;     % Pause after the reward pulse finishes
settings.buzzerSeconds = 0.5;
settings.buzzerFrequencyHz = 4000;
settings.maxWaterDeliveries = 100;   % Earned rewards, not presses or attempts
settings.outFileBase = "omission_session";
settings.saveResults = true;

%% ===================== VIDEO SETTINGS =====================
settings.videoFolder = "D:\Data\JJM\HeadFixedLeverPress";
settings.mouseID = "test";
settings.recordVideo = false;       % true enables disk video recording
settings.showVideoPreview = false;  % Independent of recording
settings.videoAdaptor = "winvideo";
settings.videoDevice = 1;
settings.videoFormat = "Y800_640x480";
settings.cameraFrameRate = "120.0005";
settings.savedVideoFrameRate = 113;

%% ===================== RUN SESSION =====================
[results,pressEvents,session] = runLeverTaskSession(settings);
