%% Variable interval: free-running cycles with uniform availability offsets.
% This retains the separate VI mode from the remote branch. There are no
% trial-start buzzers. In each fixed cycle, availability begins at a random
% uniform offset; the first selected press after it starts the tone and reward
% delay. At most one reward is earned per cycle. Uncollected availability is
% lost when the next cycle begins. This differs from the constant-hazard RI
% mode in runRandomIntervalLeverSession.m.
% Upload the same unified leverTaskControllerWindow.ino used by every GUI task.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("VI");
settings.portName = "COM4";
settings.sessionMinutes = 60;
settings.activeLevers = "LEVER2";
settings.viIntervalSec = 30;         % Fixed cycle duration; e.g. 15 or 30 seconds
settings.viToneSeconds = 1;          % Tone at earned press; 0 disables tone
settings.viToneFrequencyHz = 8000;
settings.viRewardDelaySec = 1;       % Delay from earned press to valve opening
settings.viTimeoutSec = 0;           % 0 disables post-earned-press timeout
settings.randomSeed = [];           % [] chooses/saves a new seed
settings.maxWaterDeliveries = Inf;
settings.outFileBase = "VI30_session";
settings.saveResults = true;

%% ===================== VIDEO SETTINGS =====================
settings.videoFolder = string(pwd); % Change to the rig's output folder
settings.mouseID = "test";
settings.recordVideo = false;
settings.showVideoPreview = false;
settings.videoAdaptor = "winvideo";
settings.videoDevice = 1;
settings.videoFormat = "Y800_640x480";
settings.cameraFrameRate = "120.0005";
settings.savedVideoFrameRate = 113;

%% ===================== RUN SESSION =====================
% results has one row per cycle; pressEvents contains both levers' detections.
% session.ViSchedule / session.ViRewards retain availability and valve timing.
[results,pressEvents,session] = runLeverTaskSession(settings);
