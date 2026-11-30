%% Immediate reward for each selected lever press, with individual timestamps.
% Upload this branch's shared leverTaskControllerWindow.ino once.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("IMMEDIATE");
settings.portName = "COM4";
settings.sessionMinutes = 30;
settings.activeLevers = "LEVER1";
settings.maxPresses = 100;          % Host limit on detected selected-lever presses
settings.maxWaterDeliveries = Inf;
settings.outFileBase = "immediate_session";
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
