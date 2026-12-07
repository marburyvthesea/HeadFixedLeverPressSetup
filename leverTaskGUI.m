function fig = leverTaskGUI
% Hardware check and task launcher for the unified buffered lever controller.
% Upload the matching leverTaskControllerWindow.ino, then run leverTaskGUI.
% Session data remain available in the returned figure's UserData.
base = leverTaskDefaults("TRIAL");
s = []; rx = ''; pollTimer = []; camera = [];
connected = false; serialBusy = false; setupBusy = false; running = false;
stopRequested = false; closeRequested = false;
selectedMode = ""; current = base; fields = struct;
lastLeverText = ""; lastPrinted = tic; lastPrimeRenew = [];
logLines = strings(0,1);
fig = uifigure('Name','Lever tasks - setup and session','Position',[80 70 1250 850], ...
    'CloseRequestFcn',@closeWindow,'DeleteFcn',@deletedWindow);
layout = uigridlayout(fig,[3 2]);
layout.RowHeight = {165,'1x',170}; layout.ColumnWidth = {'1x','1x'};
layout.Padding = [12 12 12 12]; layout.RowSpacing = 10; layout.ColumnSpacing = 12;

hardware = uipanel(layout,'Title','1. Check connections and prime');
hardware.Layout.Row = 1; hardware.Layout.Column = [1 2];
h = uigridlayout(hardware,[4 6]); h.RowHeight = {27,27,27,27};
h.ColumnWidth = {65,145,100,135,'1x','1x'}; h.Padding = [10 6 10 6];
place(uilabel(h,'Text','Port'),1,1);
port = uieditfield(h,'text','Value',char(base.portName)); place(port,1,2);
refreshButton = uibutton(h,'Text','Find ports','ButtonPushedFcn',@refreshPorts); place(refreshButton,1,3);
connectButton = uibutton(h,'Text','Connect','ButtonPushedFcn',@connectClicked); place(connectButton,1,4);
connectionLabel = uilabel(h,'Text','Disconnected'); place(connectionLabel,1,[5 6]);
lever1Label = uilabel(h,'Text','Lever 1: connect to inspect'); place(lever1Label,2,[1 3]);
lever2Label = uilabel(h,'Text','Lever 2: connect to inspect'); place(lever2Label,2,[4 6]);
printStates = uicheckbox(h,'Text','Print lever states','Value',false); place(printStates,3,[1 3]);
prime = uibutton(h,'state','Text','Prime solenoid ON','Value',false, ...
    'ValueChangedFcn',@primeClicked,'Enable','off'); place(prime,3,4);
pulseLabel = uilabel(h,'Text','Reward pulse: awaiting controller'); place(pulseLabel,3,[5 6]);
primeHelp = uilabel(h,'Text','Priming stops if the connection or its keepalive stops.');
place(primeHelp,4,[1 6]);

left = uipanel(layout,'Title','2. Select and configure a task');
left.Layout.Row = 2; left.Layout.Column = 1;
l = uigridlayout(left,[4 1]); l.RowHeight = {30,43,'1x',34}; l.Padding = [8 8 8 8];
task = uidropdown(l,'Items',{'Select a task...','Immediate reward after a press', ...
    'Buzzer and full-trial response','Random active window','Omission: withhold to earn reward', ...
    'Variable interval (Manusky et al. 2026)','Random interval with trial-start buzzer'}, ...
    'ItemsData',{'','IMMEDIATE','TRIAL','WINDOW','OMISSION','VI','RI'},'Value','', ...
    'ValueChangedFcn',@taskChanged); place(task,1,1);
taskDescription = uilabel(l,'Text','Check the hardware above, then select a task.', ...
    'WordWrap','on'); place(taskDescription,2,1);
parameterPanel = uipanel(l,'Title','Task settings'); place(parameterPanel,3,1);
parameterGrid = [];
buttons = uigridlayout(l,[1 3]); place(buttons,4,1);
buttons.ColumnWidth = {130,90,'1x'}; buttons.Padding = [0 0 0 0];
startButton = uibutton(buttons,'Text','Start session','ButtonPushedFcn',@startClicked,'Enable','off');
stopButton = uibutton(buttons,'Text','Stop session','ButtonPushedFcn',@stopClicked,'Enable','off');
sessionLabel = uilabel(buttons,'Text','No task selected');

right = uipanel(layout,'Title','Video'); right.Layout.Row = 2; right.Layout.Column = 2;
r = uigridlayout(right,[3 1]); r.RowHeight = {185,28,'1x'}; r.Padding = [8 8 8 8];
camGrid = uigridlayout(r,[5 4]); place(camGrid,1,1);
camGrid.RowHeight = {28,28,28,28,28}; camGrid.ColumnWidth = {105,'1x',95,'1x'};
camGrid.Padding = [0 0 0 0];
place(uilabel(camGrid,'Text','Adaptor'),1,1);
adaptor = uieditfield(camGrid,'text','Value',char(base.videoAdaptor)); place(adaptor,1,2);
place(uilabel(camGrid,'Text','Device'),1,3);
device = uieditfield(camGrid,'numeric','Value',base.videoDevice,'Limits',[1 Inf], ...
    'RoundFractionalValues','on'); place(device,1,4);
place(uilabel(camGrid,'Text','Format'),2,1);
format = uieditfield(camGrid,'text','Value',char(base.videoFormat)); place(format,2,[2 4]);
place(uilabel(camGrid,'Text','Camera FPS'),3,1);
cameraRate = uieditfield(camGrid,'text','Value',char(base.cameraFrameRate)); place(cameraRate,3,2);
place(uilabel(camGrid,'Text','Saved FPS'),3,3);
savedRate = uieditfield(camGrid,'numeric','Value',base.savedVideoFrameRate,'Limits',[0 Inf]);
place(savedRate,3,4);
recordVideo = uicheckbox(camGrid,'Text','Record session video','Value',base.recordVideo);
place(recordVideo,4,[1 2]);
showVideo = uicheckbox(camGrid,'Text','Show live video','Value',false, ...
    'ValueChangedFcn',@previewChanged); place(showVideo,4,[3 4]);
place(uilabel(camGrid,'Text','Live display and recording can be selected independently.'),5,[1 4]);
videoStatus = uilabel(r,'Text','Live display is off.'); place(videoStatus,2,1);
videoAxes = uiaxes(r); place(videoAxes,3,1);
videoAxes.XTick = []; videoAxes.YTick = []; videoAxes.Visible = 'off';
videoImage = image(videoAxes,zeros(480,640,'uint8')); colormap(videoAxes,gray(256));
videoAxes.YDir = 'reverse'; videoAxes.DataAspectRatio = [1 1 1];

logPanel = uipanel(layout,'Title','Status and lever reports');
logPanel.Layout.Row = 3; logPanel.Layout.Column = [1 2];
logGrid = uigridlayout(logPanel,[1 1]); logGrid.Padding = [4 4 4 4];
logBox = uitextarea(logGrid,'Editable','off','Value',{'Ready. Connect to check both levers.'});
cameraControls = {adaptor,device,format,cameraRate,savedRate,recordVideo,showVideo};
renderParameters(); updateAvailability();
appendLog('Upload the GUI-capable unified controller before connecting.');

    function place(component,row,column)
        component.Layout.Row = row; component.Layout.Column = column;
    end
    function appendLog(message)
        if ~isvalid(fig), return; end
        message = string(message);
        message = join(message(:),' ');
        logLines(end+1,1) = string(datetime('now','Format','HH:mm:ss'))+"  "+message;
        if numel(logLines)>250, logLines = logLines(end-249:end); end
        logBox.Value = cellstr(logLines);
        try scroll(logBox,'bottom'); catch, end
    end
    function updateAvailability()
        if ~isvalid(fig), return; end
        idle = ~running && ~setupBusy;
        connectButton.Enable = onoff(idle); refreshButton.Enable = onoff(idle && ~connected);
        port.Enable = onoff(idle && ~connected); task.Enable = onoff(idle);
        prime.Enable = onoff(idle && connected);
        printStates.Enable = onoff(idle && connected);
        startButton.Enable = onoff(idle && connected && selectedMode~="");
        stopButton.Enable = onoff(running && ~stopRequested);
        for k=1:numel(cameraControls), cameraControls{k}.Enable = onoff(idle); end
        names = fieldnames(fields);
        for k=1:numel(names)
            if isvalid(fields.(names{k})), fields.(names{k}).Enable = onoff(idle); end
        end
        if connected, connectButton.Text = 'Disconnect'; else, connectButton.Text = 'Connect'; end
    end
    function value = onoff(yes)
        if yes, value = 'on'; else, value = 'off'; end
    end
    function refreshPorts(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        try
            ports = string(serialportlist('available'));
            if isempty(ports)
                appendLog('No available serial ports were reported. You can enter a port manually.');
            else
                appendLog('Available ports: '+join(ports,', '));
                if ~ismember(string(port.Value),ports), port.Value = char(ports(1)); end
            end
        catch err
            appendLog('Port discovery: '+string(err.message));
        end
    end
    function connectClicked(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy || serialBusy, return; end
        setupBusy = true; updateAvailability();
        if connected
            disconnectHardware(true);
        else
            try
                s = serialport(string(port.Value),115200,'Timeout',1);
                configureTerminator(s,'LF');
                try setDTR(s,true); catch, end
                pause(2); flush(s); rx = '';
                if closeRequested, error('LeverGUI:Closing','Window is closing.'); end
                exchange('STOP','ACK_STOP',base.readyTimeout);
                capabilities = exchange('GET_CAPABILITIES','CAPABILITIES',base.ackTimeout);
                assert(numel(capabilities)==3 && capabilities(2)=="GUI1", ...
                    'Upload the matching GUI-capable unified .ino before using hardware controls.');
                pulse = str2double(capabilities(3));
                assert(isfinite(pulse) && pulse>0,'Invalid reward-pulse report.');
                connected = true;
                connectionLabel.Text = 'Connected; tasks and rewards are stopped';
                pulseLabel.Text = sprintf('Reward pulse: %g ms; priming OFF',pulse);
                refreshLevers();
                pollTimer = timer('ExecutionMode','fixedSpacing','Period',0.25, ...
                    'BusyMode','drop','TimerFcn',@pollHardware,'ErrorFcn',@pollFailed);
                start(pollTimer);
                appendLog('Connected. Both levers can be checked before selecting a task.');
            catch err
                disconnectHardware(false);
                appendLog('Connection failed: '+string(err.message));
                if ~closeRequested && isvalid(fig), uialert(fig,err.message,'Connection failed'); end
            end
        end
        setupBusy = false; updateAvailability(); settlePendingClose();
    end
    function tokens = exchange(command,prefix,timeout)
        if serialBusy, error('LeverGUI:Busy','A hardware request is already in progress.'); end
        if isempty(s), error('LeverGUI:Disconnected','Connect to the controller first.'); end
        serialBusy = true;
        try
            writeline(s,string(command)); clock = tic; tokens = strings(0,1);
            while toc(clock)<timeout
                available = s.NumBytesAvailable;
                if available>0
                    bytes = read(s,available,'uint8'); rx = [rx char(bytes(:)')]; %#ok<AGROW>
                    assert(numel(rx)<65536,'Invalid serial receive backlog.');
                end
                pos = find(rx==char(10),1);
                if isempty(pos), pause(0.005); continue; end
                line = string(strtrim(rx(1:pos-1))); rx = rx(pos+1:end);
                if line=="", continue; end
                candidate = split(line,',');
                if candidate(1)==string(prefix), tokens = candidate; break; end
                if candidate(1)=="ERROR"
                    error('LeverGUI:Controller','Controller: %s',line);
                end
                assert(ismember(candidate(1),["READY","ACK_STOP"]), ...
                    'Unexpected controller reply: %s',line);
            end
            assert(~isempty(tokens),'No response to %s. Check the port and matching firmware.',string(command));
        catch err
            serialBusy = false; rethrow(err);
        end
        serialBusy = false;
    end
    function active = refreshLevers()
        report = exchange('GET_LEVERS','LEVERS',0.8);
        assert(numel(report)==9 && all(ismember(report(2:3),["PRESSED","RELEASED","INVALID"])), ...
            'Malformed lever-state report.');
        bits = str2double(report(4:8)); pulse = str2double(report(9));
        assert(all(ismember(bits,[0 1])) && isfinite(pulse) && pulse>0,'Invalid lever contact/pulse values.');
        lever1Label.Text = sprintf('Lever 1: %s (NO %s, NC %s)',report(2),contact(bits(1)),contact(bits(2)));
        lever2Label.Text = sprintf('Lever 2: %s (NO %s, NC %s)',report(3),contact(bits(3)),contact(bits(4)));
        lever1Label.FontColor = stateColor(report(2)); lever2Label.FontColor = stateColor(report(3));
        active = bits(5)==1;
        pulseLabel.Text = sprintf('Reward pulse: %g ms; priming %s',pulse,onoff(active));
        text = join(report(2:end),',');
        if printStates.Value && (text~=lastLeverText || toc(lastPrinted)>=1)
            appendLog('LEVERS: '+text); fprintf('LEVERS,%s\n',text); lastPrinted = tic;
        end
        lastLeverText = text;
    end
    function label = contact(closed)
        if closed, label = 'closed'; else, label = 'open'; end
    end
    function color = stateColor(state)
        if state=="PRESSED", color = [0.65 0.22 0.02];
        elseif state=="RELEASED", color = [0 0.45 0.24];
        else, color = [0.65 0.40 0]; end
    end
    function pollHardware(~,~)
        if ~isvalid(fig) || ~connected || running || setupBusy || serialBusy || closeRequested, return; end
        try
            % Inspect actual state before renewing: a watchdog expiry/reset
            % requires a new user click and must never reopen the solenoid.
            actualPrime = refreshLevers();
            if closeRequested, settlePendingClose(); return; end
            if prime.Value
                if ~actualPrime || isempty(lastPrimeRenew) || toc(lastPrimeRenew)>1.5
                    prime.Value = false; prime.Text = 'Prime solenoid ON'; lastPrimeRenew = [];
                    requirePrime('OFF');
                    appendLog('Priming stopped; click ON again to restart it.');
                else
                    requirePrime('ON'); lastPrimeRenew = tic;
                    % An OFF click can run while exchange() yields for bytes.
                    if ~prime.Value, requirePrime('OFF'); lastPrimeRenew = []; end
                end
            elseif actualPrime
                requirePrime('OFF'); lastPrimeRenew = [];
            end
        catch err
            appendLog('Hardware monitor stopped: '+string(err.message));
            disconnectHardware(false);
        end
        updateAvailability(); settlePendingClose();
    end
    function pollFailed(~,event)
        if ~isvalid(fig), return; end
        message = 'Hardware monitor stopped.';
        try message = event.Data.Message; catch, end
        appendLog(message); disconnectHardware(false); updateAvailability();
    end
    function requirePrime(value)
        ack = exchange('SET_PRIME,'+string(value),'ACK_PRIME',0.8);
        assert(numel(ack)==2 && ack(2)==string(value),'Priming command was not confirmed.');
    end
    function primeClicked(~,~)
        if ~isvalid(fig), return; end
        if closeRequested || running || setupBusy || serialBusy || ~connected
            prime.Value = false; prime.Text = 'Prime solenoid ON'; lastPrimeRenew = []; return;
        end
        setupBusy = true; updateAvailability();
        try
            if prime.Value
                requirePrime('ON'); lastPrimeRenew = tic;
                prime.Text = 'Priming ON - click to stop'; appendLog('Solenoid priming ON.');
            else
                requirePrime('OFF'); lastPrimeRenew = [];
                prime.Text = 'Prime solenoid ON'; appendLog('Solenoid priming OFF.');
            end
            refreshLevers();
        catch err
            if isvalid(fig), prime.Value = false; prime.Text = 'Prime solenoid ON'; end
            lastPrimeRenew = [];
            if contains(string(err.message),'DATA_PENDING')
                appendLog('The controller holds an unsaved trial. Start a session to recover it before priming.');
            else
                disconnectHardware(false);
                appendLog('Priming stopped: '+string(err.message));
            end
        end
        setupBusy = false; updateAvailability(); settlePendingClose();
    end
    function stopPolling()
        saved = pollTimer; pollTimer = [];
        if ~isempty(saved)
            try stop(saved); catch, end
            try delete(saved); catch, end
        end
    end
    function disconnectHardware(confirmStop)
        stopPolling(); lastPrimeRenew = [];
        if isvalid(fig), prime.Value = false; prime.Text = 'Prime solenoid ON'; end
        if ~isempty(s)
            if confirmStop && ~serialBusy
                try requirePrime('OFF'); catch, end
                try exchange('STOP','ACK_STOP',base.ackTimeout); catch, end
            else
                try writeline(s,'SET_PRIME,OFF'); catch, end
                try writeline(s,'STOP'); catch, end
            end
            saved = s; s = []; rx = '';
            try delete(saved); catch, end
        end
        connected = false;
        if isvalid(fig)
            connectionLabel.Text = 'Disconnected';
            lever1Label.Text = 'Lever 1: connect to inspect'; lever2Label.Text = 'Lever 2: connect to inspect';
        end
    end
    function taskChanged(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        previous = current; previousMode = selectedMode;
        if selectedMode~=""
            try previous = readSettings(); catch, end
        end
        selectedMode = string(task.Value);
        if selectedMode~=""
            current = leverTaskDefaults(selectedMode);
            common = {'sessionMinutes','activeLevers','videoFolder','mouseID','outFileBase'};
            % VI has its own session length (60 min in Manusky et al. 2026);
            % do not carry a duration into or out of it.
            if selectedMode=="VI" || previousMode=="VI", common = common(2:end); end
            for k=1:numel(common)
                if isfield(previous,common{k}), current.(common{k}) = previous.(common{k}); end
            end
        end
        renderParameters(); updateAvailability();
    end
    function renderParameters()
        if ~isempty(parameterGrid), delete(parameterGrid); end
        fields = struct;
        if selectedMode==""
            parameterGrid = uigridlayout(parameterPanel,[1 1]);
            uilabel(parameterGrid,'Text','Select a task to show its inputs.','WordWrap','on');
            taskDescription.Text = 'Check the hardware above, then select a task.';
            sessionLabel.Text = 'No task selected'; return;
        end
        specs = {'sessionMinutes','Session duration (min)','number'; ...
            'activeLevers','Active lever(s)','levers'; ...
            'videoFolder','Output folder','folder'; ...
            'mouseID','Mouse / session ID','text'; ...
            'outFileBase','Output file base','text'};
        if selectedMode=="IMMEDIATE"
            specs = [specs; {'maxPresses','Selected presses limit (Inf = off)','limit'}];
            taskDescription.Text = 'deliverWaterImmediatelyAfterEveryPress_selectLevers_unified.m: a selected-lever press earns a pulse.';
        elseif selectedMode=="OMISSION"
            specs = [specs; {'omissionIntervalSec','Required withhold time (s)','number'; ...
                'resetDelaySec','Pause after a press (s)','number'; ...
                'interTrialDelaySec','Pause after a reward (s)','number'; ...
                'buzzerSeconds','Buzzer duration (s)','number'; ...
                'buzzerFrequencyHz','Buzzer frequency (Hz)','number'}];
            taskDescription.Text = 'runOmissionLeverSessionVideoRecord.m: a selected-lever press cancels the interval; withholding earns a reward.';
        elseif selectedMode=="VI"
            specs = [specs; {'viIntervalSec','Interval T (s): 15 = VI15, 30 = VI30','number'; ...
                'viToneSeconds','Tone at rewarded press (s)','number'; ...
                'viToneFrequencyHz','Tone frequency (Hz)','number'; ...
                'viRewardDelaySec','Press-to-reward delay (s)','number'; ...
                'viTimeoutSec','Post-reward timeout (s, 0 = off)','number'; ...
                'randomSeed','Random seed (blank = new)','seed'}];
            taskDescription.Text = 'runVariableIntervalLeverSession.m: no trials. Once per interval a reward arms at a random time; the next selected press earns tone + reward.';
        elseif selectedMode=="RI"
            specs = [specs; {'riMeanIntervalSeconds','Mean arming time (s)','number'; ...
                'trialSeconds','Trial cap (s); keep >= 4x the mean','number'; ...
                'interTrialSeconds','Pause after pulse / cap (s)','number'; ...
                'buzzerSeconds','Trial-start buzzer (s)','number'; ...
                'buzzerFrequencyHz','Buzzer frequency (Hz)','number'; ...
                'randomSeed','Random seed (blank = new)','seed'}];
            taskDescription.Text = 'runRandomIntervalLeverSession.m: buzzer starts each trial; the reward arms silently after an exponential delay; the next selected press delivers water at once.';
        else
            specs = [specs; {'trialSeconds','Total trial duration (s)','number'; ...
                'interTrialSeconds','Pause after trial / pulse (s)','number'; ...
                'buzzerSeconds','Buzzer duration (s)','number'; ...
                'buzzerFrequencyHz','Buzzer frequency (Hz)','number'}];
            if selectedMode=="WINDOW"
                specs = [specs; {'windowStartMin','Earliest active onset (s)','window'; ...
                    'windowStartMax','Latest active onset (s)','window'; ...
                    'windowLengthMin','Shortest active duration (s)','window'; ...
                    'windowLengthMax','Longest active duration (s)','window'; ...
                    'randomSeed','Random seed (blank = new)','seed'}];
                taskDescription.Text = 'runRandomActiveWindowLeverSession.m: press times are buffered; selected presses inside the active window qualify.';
            else
                taskDescription.Text = 'runBuzzerLeverSessionVideoRecord_unified.m: selected presses during the full trial qualify; press times are buffered.';
            end
        end
        specs = [specs; {'maxWaterDeliveries','Reward limit (Inf = off)','limit'}];
        parameterGrid = uigridlayout(parameterPanel,[size(specs,1) 3]);
        parameterGrid.ColumnWidth = {205,'1x',34}; parameterGrid.RowHeight = repmat({28},1,size(specs,1));
        parameterGrid.Padding = [6 6 6 6]; parameterGrid.Scrollable = 'on';
        for k=1:size(specs,1)
            name = specs{k,1}; type = specs{k,3};
            place(uilabel(parameterGrid,'Text',specs{k,2}),k,1);
            if strcmp(type,'levers')
                component = uidropdown(parameterGrid,'Items',{'BOTH','LEVER1','LEVER2'},'Value',char(current.activeLevers));
            elseif strcmp(type,'number') || strcmp(type,'window')
                value = fieldValue(name);
                component = uieditfield(parameterGrid,'numeric','Value',value,'Limits',[0 Inf]);
            else
                value = fieldValue(name);
                if strcmp(type,'seed') && isempty(value), value = ""; end
                component = uieditfield(parameterGrid,'text','Value',char(string(value)));
            end
            fields.(name) = component;
            if strcmp(type,'folder')
                place(component,k,2);
                browse = uibutton(parameterGrid,'Text','...','ButtonPushedFcn',@browseFolder); place(browse,k,3);
            else
                place(component,k,[2 3]);
            end
        end
        sessionLabel.Text = 'Ready to start after connection';
    end
    function value = fieldValue(name)
        if strcmp(name,'windowStartMin'), value = current.windowStartRangeSeconds(1);
        elseif strcmp(name,'windowStartMax'), value = current.windowStartRangeSeconds(2);
        elseif strcmp(name,'windowLengthMin'), value = current.activeWindowLengthRangeSeconds(1);
        elseif strcmp(name,'windowLengthMax'), value = current.activeWindowLengthRangeSeconds(2);
        else, value = current.(name); end
    end
    function browseFolder(~,~)
        if ~isvalid(fig) || closeRequested || running || ~isfield(fields,'videoFolder'), return; end
        chosen = uigetdir(fields.videoFolder.Value,'Choose session output folder');
        if ~isequal(chosen,0), fields.videoFolder.Value = chosen; end
    end
    function settings = readSettings()
        assert(selectedMode~="",'Select a task first.');
        settings = leverTaskDefaults(selectedMode);
        names = fieldnames(fields);
        for k=1:numel(names)
            name = names{k}; value = fields.(name).Value;
            if ismember(name,{'windowStartMin','windowStartMax','windowLengthMin','windowLengthMax'}), continue; end
            if strcmp(name,'randomSeed')
                if strlength(strtrim(string(value)))==0, settings.randomSeed = [];
                else, settings.randomSeed = str2double(value); end
            elseif ismember(name,{'maxPresses','maxWaterDeliveries'})
                settings.(name) = str2double(value);
            elseif isnumeric(value)
                settings.(name) = value;
            else
                settings.(name) = string(value);
            end
        end
        if selectedMode=="WINDOW"
            settings.windowStartRangeSeconds = [fields.windowStartMin.Value fields.windowStartMax.Value];
            settings.activeWindowLengthRangeSeconds = [fields.windowLengthMin.Value fields.windowLengthMax.Value];
        end
        settings.portName = string(port.Value); settings.baudRate = 115200;
        settings.videoAdaptor = string(adaptor.Value); settings.videoDevice = device.Value;
        settings.videoFormat = string(format.Value); settings.cameraFrameRate = string(cameraRate.Value);
        settings.savedVideoFrameRate = savedRate.Value;
        settings.recordVideo = recordVideo.Value; settings.showVideoPreview = showVideo.Value;
        settings.saveResults = true;
    end
    function previewChanged(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        setupBusy = true; updateAvailability(); stopPreview();
        if showVideo.Value
            try
                camera = videoinput(adaptor.Value,device.Value,format.Value);
                if closeRequested || ~isvalid(fig), error('LeverGUI:Closing','Window is closing.'); end
                source = getselectedsource(camera);
                if strlength(string(cameraRate.Value))>0, source.FrameRate = cameraRate.Value; end
                camera.ReturnedColorSpace = 'grayscale';
                if ~isvalid(videoImage)
                    videoImage = image(videoAxes,zeros(480,640,'uint8')); colormap(videoAxes,gray(256));
                end
                preview(camera,videoImage); videoStatus.Text = 'Live display is on.';
            catch err
                stopPreview();
                if isvalid(fig), showVideo.Value = false; end
                appendLog('Video display: '+string(err.message));
                if ~closeRequested && isvalid(fig), uialert(fig,err.message,'Video display unavailable'); end
            end
        end
        setupBusy = false; updateAvailability(); settlePendingClose();
    end
    function stopPreview()
        saved = camera; camera = [];
        if ~isempty(saved)
            try closepreview(saved); catch, end
            try stop(saved); catch, end
            try delete(saved); catch, end
        end
        if isvalid(fig), videoStatus.Text = 'Live display is off.'; end
    end
    function startClicked(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy || serialBusy || ~connected || selectedMode=="", return; end
        try settings = readSettings(); catch err
            uialert(fig,err.message,'Task settings'); return;
        end
        stopRequested = false; running = true; updateAvailability();
        disconnectHardware(true); stopPreview();
        if closeRequested || ~isvalid(fig)
            running = false; updateAvailability(); settlePendingClose(); return;
        end
        settings.ShouldStopFcn = @shouldStop;
        settings.StatusFcn = @sessionStatus;
        sessionLabel.Text = 'Starting session...';
        appendLog('Starting '+selectedMode+' session.');
        try
            [results,events,session] = runLeverTaskSession(settings);
            if isvalid(fig)
                fig.UserData = struct('Results',results,'PressEvents',events,'Session',session);
                if isfield(session,'OutputFolder'), appendLog('Session output: '+string(session.OutputFolder)); end
                if isfield(session,'Error') && strlength(string(session.Error))>0
                    appendLog('Session error: '+string(session.Error));
                else
                    appendLog('Session finished; results are in the output folder and figure UserData.');
                end
            end
        catch err
            appendLog('Session failed: '+string(err.message));
            if ~closeRequested && isvalid(fig), uialert(fig,err.message,'Session failed'); end
        end
        running = false; stopRequested = false;
        if isvalid(fig), sessionLabel.Text = 'Session ended; reconnect for hardware checks'; end
        updateAvailability(); settlePendingClose();
    end
    function sessionStatus(message)
        if ~isvalid(fig), return; end
        sessionLabel.Text = char(string(message)); appendLog(message); drawnow limitrate;
    end
    function yes = shouldStop()
        yes = stopRequested || closeRequested || ~isvalid(fig);
    end
    function stopClicked(~,~)
        if ~isvalid(fig), stopRequested = true; return; end
        stopRequested = true; stopButton.Enable = 'off';
        appendLog('Stop requested. The session runner will stop and save its data.');
    end
    function closeWindow(~,~)
        closeRequested = true; stopRequested = true; stopPolling();
        if running
            updateAvailability(); appendLog('Stopping and saving before closing...'); return;
        end
        if serialBusy || setupBusy, return; end
        finishClose();
    end
    function settlePendingClose()
        if ~isvalid(fig), return; end
        if closeRequested && ~running && ~serialBusy && ~setupBusy
            finishClose();
        end
    end
    function finishClose()
        stopPolling(); disconnectHardware(true); stopPreview();
        if isvalid(fig), delete(fig); end
    end
    function deletedWindow(~,~)
        % DeleteFcn is also a fallback for programmatic delete/close-all.
        closeRequested = true; stopRequested = true;
        stopPolling();
        if ~running
            if ~isempty(s)
                try writeline(s,'SET_PRIME,OFF'); catch, end
                try writeline(s,'STOP'); catch, end
                saved = s; s = []; try delete(saved); catch, end
            end
            stopPreview();
        else
            stopRequested = true; closeRequested = true;
        end
    end
end
