%% Cued continuous reinforcement: buzzer, immediate availability, press reward.
% Upload the included unified leverTaskControllerWindow.ino once. That same
% sketch runs all seven GUI and standalone task modes.
% Run USER SETTINGS, VIDEO SETTINGS, then RUN SESSION.
%
% Every buzzer marks immediate availability on the selected lever(s). There is
% no random arming wait and no trial deadline. The first fresh active-lever
% press opens water immediately and ends that availability period. After the
% pulse closes and the configured pause/readout completes, the next buzzer
% starts another opportunity. Held levers require release and a fresh press.
% Both levers' timestamps are buffered while armed. Presses during the reward
% pulse and pause are ignored and are not timestamped.
clear; clc;

%% ===================== USER SETTINGS =====================
settings = leverTaskDefaults("CRF");
settings.portName = "COM4";
settings.sessionMinutes = 40;         % Final session cutoff
settings.activeLevers = "LEVER2";    % "LEVER1", "LEVER2", or "BOTH"
settings.maxWaterDeliveries = 100;    % Inf disables the reward cap
settings.interTrialSeconds = 1;      % Minimum pause AFTER the water pulse closes
settings.buzzerSeconds = 0.5;         % Sound at each re-arming; availability is immediate
settings.buzzerFrequencyHz = 4000;
settings.outFileBase = "cued_CRF_session";
settings.saveResults = true;          % Required: durable MAT checkpoint before ACK

%% ===================== VIDEO SETTINGS =====================
settings.videoFolder = "D:\Data\JJM\HeadFixedLeverPress";
settings.mouseID = "test";
settings.recordVideo = false;
settings.showVideoPreview = false;   % Independent of recording
settings.videoAdaptor = "winvideo";
settings.videoDevice = 1;
settings.videoFormat = "Y800_640x480";
settings.cameraFrameRate = "120.0005";
settings.savedVideoFrameRate = 113;

%% ===================== RUN SESSION =====================
% Results retain availability starts, rewarded-press times and reward commands.
% pressEvents holds both levers' in-availability detections with Arduino times.
[results,pressEvents,session] = runLeverTaskSession(settings);
