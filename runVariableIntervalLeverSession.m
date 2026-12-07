%% Variable-interval (VI) training after Manusky et al. 2026
% "Goal-directed actions and habits in head-fixed mice", Front. Behav. Neurosci.
% 20:1751553, doi:10.3389/fnbeh.2026.1751553. The schedule is the one in the
% Otis-lab REACHER operant_VI firmware that the paper used:
%   - Cycles of viIntervalSec run back to back for the whole session. There
%     are no trials, no trial-onset cue and no pauses.
%   - In each cycle the reward becomes available at a uniformly random time
%     and stays available until the cycle ends.
%   - The first selected-lever press after that starts the tone at once and
%     opens the valve viRewardDelaySec later. One reward per cycle at most;
%     an uncollected reward is lost at the end of its cycle.
%   - All other presses, and all presses on the other lever, do nothing.
% Paper sequence after FR1 acquisition: VI15 for 1 day, then VI30 for 2 days
% (limited training) or 7 days (overtraining); one 60-min session per day.
% Upload this branch's shared leverTaskControllerWindow.ino once.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("VI");
settings.portName = "COM4";
settings.sessionMinutes = 60;        % Paper: 60 min
settings.activeLevers = "LEVER2";    % The other lever is the inactive lever
settings.viIntervalSec = 30;         % 15 = VI15 (day 1), 30 = VI30
settings.viToneSeconds = 1;          % Paper: 1 s tone at the rewarded press; 0 = no tone
settings.viToneFrequencyHz = 8000;   % Paper: 8 kHz
settings.viRewardDelaySec = 1;       % Paper: reward follows the tone (valve opens at tone offset)
settings.viTimeoutSec = 0;           % 0 = off, as in the 2025 REACHER VI sketch
settings.randomSeed = [];            % [] draws and saves a new seed; an integer repeats a schedule
settings.maxWaterDeliveries = Inf;   % Paper: no cap (at most one reward per interval)
settings.outFileBase = "VI30_session";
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
% results: one row per cycle. pressEvents: every press of both levers with
% its class (Phase). session.ViSchedule / session.ViRewards: availability
% times and valve-opening times.
[results,pressEvents,session] = runLeverTaskSession(settings);
