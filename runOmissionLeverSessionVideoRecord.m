%% Omission: reward after a full press-free interval; a press resets the interval.
% Selected-lever presses cancel the current attempt without reward. After the
% reset delay, the next cued interval begins. Both levers' in-interval press
% times are saved. This preserves the existing omission training contingency.
% Upload this branch's shared leverTaskControllerWindow.ino once.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("OMISSION");
settings.portName = "COM4";
settings.sessionMinutes = 30;
settings.activeLevers = "BOTH";
settings.omissionIntervalSec = 20;
settings.resetDelaySec = 1;
settings.interTrialDelaySec = 1;
settings.buzzerSeconds = 0.5;
settings.buzzerFrequencyHz = 4000;
settings.maxWaterDeliveries = Inf;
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
