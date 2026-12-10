function fig = leverTaskGUI
% Hardware check and task launcher for the unified buffered lever controller.
% Upload the matching leverTaskControllerWindow.ino, then run leverTaskGUI.
% Session data remain available in the returned figure's UserData.
guiFolder = fileparts(mfilename('fullpath'));
verifySessionFiles(guiFolder);
base = leverTaskDefaults("TRIAL");
transferConfig = leverGlobusDefaults();
transferJob = []; transferWindow = []; lastSavedSession = struct;
transferPreferenceMessage = "";
try
    storedTransfer = getpref('LeverTaskGUI','GlobusTransferSettings',struct());
    if isstruct(storedTransfer) && isscalar(storedTransfer)
        transferNames = fieldnames(transferConfig);
        for transferIndex = 1:numel(transferNames)
            name = transferNames{transferIndex};
            if isfield(storedTransfer,name), transferConfig.(name) = storedTransfer.(name); end
        end
    end
    if transferConfig.autoRunAfterSession
        buildLeverGlobusCommand(transferConfig,transferConfig.autoSelection);
    end
catch transferPreferenceError
    transferConfig = leverGlobusDefaults();
    transferPreferenceMessage = "Transfer preferences were not loaded: "+string(transferPreferenceError.message);
end
s = []; rx = ''; pollTimer = []; camera = [];
connected = false; serialBusy = false; setupBusy = false; running = false;
stopRequested = false; closeRequested = false;
selectedMode = ""; current = base; fields = struct;
normalSessionMinutes = base.sessionMinutes;
viDefaults = leverTaskDefaults("VI"); viSessionMinutes = viDefaults.sessionMinutes;
windowSummary = []; windowValid = true; updatingWindow = false;
mouseLookup = struct; lookupProcessedID = ""; lookupProcessedFile = "";
lookupWasEnabled = false; applyingMouseLookup = false;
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
l = uigridlayout(left,[5 1]); l.RowHeight = {30,43,95,'1x',34}; l.Padding = [8 8 8 8];
task = uidropdown(l,'Items',{'Select a task...','Immediate reward after a press', ...
    'Buzzer and full-trial response','Random active window','Omission: withhold to earn reward', ...
    'Random interval: buzzer then arm','Variable interval: free-running cycles', ...
    'Continuous reinforcement + buzzer'}, ...
    'ItemsData',{'','IMMEDIATE','TRIAL','WINDOW','OMISSION','RI','VI','CRF'},'Value','', ...
    'ValueChangedFcn',@taskChanged,'Tag','taskMode'); place(task,1,1);
taskDescription = uilabel(l,'Text','Check the hardware above, then select a task.', ...
    'WordWrap','on'); place(taskDescription,2,1);
csvPanel = uipanel(l,'Title','Mouse-to-lever CSV (optional)'); place(csvPanel,3,1);
csvGrid = uigridlayout(csvPanel,[2 4]);
csvGrid.RowHeight = {26,30}; csvGrid.ColumnWidth = {95,'1x',60,85};
csvGrid.Padding = [5 3 5 3];
useMouseCSV = uicheckbox(csvGrid,'Text','Use CSV','Value',false, ...
    'ValueChangedFcn',@mouseCSVChanged,'Tag','useMouseLeverCSV'); place(useMouseCSV,1,1);
mouseCSVFile = uieditfield(csvGrid,'text','Value','', ...
    'Placeholder','CSV with MouseID and ActiveLever', ...
    'ValueChangedFcn',@mouseCSVChanged,'Tag','mouseLeverCSVFile'); place(mouseCSVFile,1,[2 3]);
browseMouseCSV = uibutton(csvGrid,'Text','Browse...','ButtonPushedFcn',@browseMouseCSVFile);
place(browseMouseCSV,1,4);
mouseCSVStatus = uilabel(csvGrid,'Text','Manual lever selection.','WordWrap','on', ...
    'Tag','mouseLeverCSVStatus'); place(mouseCSVStatus,2,[1 3]);
lookupMouseButton = uibutton(csvGrid,'Text','Lookup now','ButtonPushedFcn',@lookupMouseNow, ...
    'Enable','off','Tag','lookupMouseLever'); place(lookupMouseButton,2,4);
mouseLookup = newLookupRecord("");
parameterPanel = uipanel(l,'Title','Task settings'); place(parameterPanel,4,1);
parameterGrid = [];
buttons = uigridlayout(l,[1 3]); place(buttons,5,1);
buttons.ColumnWidth = {130,90,'1x'}; buttons.Padding = [0 0 0 0];
startButton = uibutton(buttons,'Text','Start session','ButtonPushedFcn',@startClicked,'Enable','off');
stopButton = uibutton(buttons,'Text','Stop session','ButtonPushedFcn',@stopClicked,'Enable','off');
sessionLabel = uilabel(buttons,'Text','No task selected');

right = uipanel(layout,'Title','Video'); right.Layout.Row = 2; right.Layout.Column = 2;
r = uigridlayout(right,[4 1]); r.RowHeight = {185,28,'1x',34}; r.Padding = [8 8 8 8];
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
transferButton = uibutton(r,'Text','Globus transfers...', ...
    'ButtonPushedFcn',@openTransfers,'Tag','globusTransfers'); place(transferButton,4,1);

logPanel = uipanel(layout,'Title','Status and lever reports');
logPanel.Layout.Row = 3; logPanel.Layout.Column = [1 2];
logGrid = uigridlayout(logPanel,[1 1]); logGrid.Padding = [4 4 4 4];
logBox = uitextarea(logGrid,'Editable','off','Value',{'Ready. Connect to check both levers.'});
cameraControls = {adaptor,device,format,cameraRate,savedRate,recordVideo,showVideo};
renderParameters(); updateAvailability();
appendLog('Upload the GUI-capable unified controller before connecting.');
if transferPreferenceMessage~="", appendLog(transferPreferenceMessage); end
if transferConfig.autoRunAfterSession
    appendLog("Globus scripts will run after a successful saved session: "+string(transferConfig.autoSelection));
end

    function verifySessionFiles(folder)
        % Keep the complete GUI bundle together and reject stale path copies.
        names = {'leverTaskGUI','leverTaskDefaults','runLeverTaskSession', ...
            'runBufferedLeverSession','decodeBufferedLeverTrial','runLiveLeverSession', ...
            'leverWindowPreset','lookupMouseLever','isLeverBridgeDiagnostic', ...
            'leverGlobusDefaults','buildLeverGlobusCommand','startLeverGlobusTransfer', ...
            'LeverGlobusJob','leverGlobusTransferWindow'};
        present = cellfun(@(name) isfile(fullfile(folder,[name '.m'])),names);
        if ~all(present)
            error('LeverGUI:MissingFiles', ...
                'Missing GUI helper files: %s. Extract the complete MATLAB bundle into one folder: %s', ...
                strjoin(names(~present),', '),folder);
        end
        addpath(folder,'-begin');
        for fileIndex = 1:numel(names)
            expected = fullfile(folder,[names{fileIndex} '.m']);
            resolved = which(names{fileIndex});
            if ispc, matches = strcmpi(resolved,expected);
            else, matches = strcmp(resolved,expected); end
            if ~matches
                error('LeverGUI:ShadowedFiles', ...
                    'MATLAB resolves %s from another folder: %s. Set Current Folder to %s and relaunch the GUI.', ...
                    names{fileIndex},resolved,folder);
            end
        end
    end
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
        launcherActive = transferIsRunning();
        connectButton.Enable = onoff(idle); refreshButton.Enable = onoff(idle && ~connected);
        port.Enable = onoff(idle && ~connected); task.Enable = onoff(idle);
        prime.Enable = onoff(idle && connected);
        printStates.Enable = onoff(idle && connected);
        startButton.Enable = onoff(idle && connected && selectedMode~="" && windowValid && ~launcherActive);
        stopButton.Enable = onoff(running && ~stopRequested);
        transferButton.Enable = onoff(idle);
        if launcherActive
            transferButton.Text = 'Globus transfers... (scripts running)';
        elseif transferConfig.autoRunAfterSession
            transferButton.Text = 'Globus transfers... (automatic after save ON)';
        else
            transferButton.Text = 'Globus transfers...';
        end
        useMouseCSV.Enable = onoff(idle); mouseCSVFile.Enable = onoff(idle);
        browseMouseCSV.Enable = onoff(idle);
        lookupMouseButton.Enable = onoff(idle && useMouseCSV.Value && selectedMode~="");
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
    function openTransfers(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        if ~isempty(transferWindow) && isvalid(transferWindow)
            transferWindow.Visible = 'on';
            try figure(transferWindow); catch, end
            return;
        end
        controller = struct('GetConfigFcn',@getTransferConfig,'SetConfigFcn',@setTransferConfig, ...
            'RunFcn',@runTransfers,'GetJobFcn',@getTransferJob,'CanRunFcn',@canRunTransfers);
        transferWindow = leverGlobusTransferWindow(controller);
    end
    function value = getTransferConfig()
        value = transferConfig;
    end
    function setTransferConfig(value)
        assert(isvalid(fig) && ~closeRequested && ~running && ~setupBusy && ~transferIsRunning(), ...
            'Transfer settings can be changed while acquisition and the launcher are stopped.');
        assert(isstruct(value) && isscalar(value),'Supply one transfer configuration.');
        candidate = leverGlobusDefaults(); names = fieldnames(candidate);
        for fieldIndex = 1:numel(names)
            if isfield(value,names{fieldIndex}), candidate.(names{fieldIndex}) = value.(names{fieldIndex}); end
        end
        validateattributes(candidate.autoRunAfterSession,{'logical','numeric'},{'scalar','finite'});
        assert(ismember(candidate.autoRunAfterSession,[0 1]),'Choose automatic transfers on or off.');
        candidate.autoRunAfterSession = logical(candidate.autoRunAfterSession);
        candidate.autoSelection = upper(string(candidate.autoSelection));
        assert(isscalar(candidate.autoSelection) && ...
            ismember(candidate.autoSelection,["BOTH","ROOM_TO_FSM","FSM_TO_QUEST"]),'Invalid transfer sequence.');
        if candidate.autoRunAfterSession
            % Validation builds argv only. Enabling automatic mode never runs SSH.
            buildLeverGlobusCommand(candidate,candidate.autoSelection);
        end
        transferConfig = candidate;
        try setpref('LeverTaskGUI','GlobusTransferSettings',transferConfig); catch prefError
            appendLog("Transfer settings apply for this window; preferences could not be saved: "+string(prefError.message));
        end
        updateAvailability();
    end
    function job = getTransferJob()
        job = transferJob;
    end
    function yes = transferIsRunning()
        yes = false;
        if ~isempty(transferJob) && isvalid(transferJob)
            status = transferJob.poll(); yes = status.Running;
        end
    end
    function yes = canRunTransfers()
        yes = isvalid(fig) && ~closeRequested && ~running && ~setupBusy && ~transferIsRunning();
    end
    function runTransfers(selection)
        assert(canRunTransfers(),'Finish acquisition or the existing launcher before running transfer scripts.');
        logFolder = fullfile(guiFolder,'transfer_logs');
        if isfield(lastSavedSession,'OutputFolder') && isfolder(lastSavedSession.OutputFolder)
            logFolder = fullfile(lastSavedSession.OutputFolder,'transfer_logs');
        end
        transferJob = startLeverGlobusTransfer(transferConfig,string(selection),logFolder);
        status = transferJob.poll();
        appendLog("Globus script launcher started. Log: "+string(status.LogFile));
        updateAvailability();
    end
    function launchAfterSavedSession(session)
        if isfield(session,'OutputFolder'), lastSavedSession = session; end
        if ~transferConfig.autoRunAfterSession || closeRequested || ~isvalid(fig), return; end
        eligible = isfield(session,'Error') && strlength(string(session.Error))==0 && ...
            isfield(session,'StopAcknowledged') && session.StopAcknowledged && ...
            isfield(session,'Start') && isscalar(session.Start) && ~isnat(session.Start) && ...
            isfield(session,'MatFile') && isfile(session.MatFile);
        if ~eligible
            appendLog('Automatic transfers skipped: the session did not finish saving with a confirmed STOP.'); return;
        end
        try
            runTransfers(transferConfig.autoSelection);
            openTransfers([],[]);
        catch transferError
            appendLog("Session data is saved; transfer scripts did not launch: "+string(transferError.message));
        end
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
                if isLeverBridgeDiagnostic(line)
                    appendLog("USB bridge diagnostic: "+line); continue;
                end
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
        previous = current;
        if selectedMode~=""
            try previous = readSettings(); catch, end
        end
        if selectedMode=="VI", viSessionMinutes = previous.sessionMinutes;
        else, normalSessionMinutes = previous.sessionMinutes; end
        current = previous;
        selectedMode = string(task.Value);
        if selectedMode~=""
            current = leverTaskDefaults(selectedMode);
            if selectedMode=="VI", current.sessionMinutes = viSessionMinutes;
            else, current.sessionMinutes = normalSessionMinutes; end
            common = {'activeLevers','videoFolder','mouseID','outFileBase', ...
                'readyTimeout','ackTimeout','serialStallGraceSeconds'};
            for k=1:numel(common)
                if isfield(previous,common{k}), current.(common{k}) = previous.(common{k}); end
            end
        end
        renderParameters(); updateAvailability();
    end
    function renderParameters()
        if ~isempty(parameterGrid), delete(parameterGrid); end
        fields = struct; windowSummary = []; windowValid = true;
        if selectedMode==""
            parameterGrid = uigridlayout(parameterPanel,[1 1]);
            uilabel(parameterGrid,'Text','Select a task to show its inputs.','WordWrap','on');
            taskDescription.Text = 'Check the hardware above, then select a task.';
            sessionLabel.Text = 'No task selected'; updateMouseLookup(false); return;
        end
        specs = {'sessionMinutes','Session duration (min)','number'; ...
            'activeLevers','Active lever(s)','levers'};
        if selectedMode=="OMISSION", specs{1,2} = 'Final time limit (min)'; end
        if selectedMode=="WINDOW"
            specs = [specs; {'windowPreset','Window schedule','preset'; ...
                'windowSummary','Active time','summary'}];
        end
        specs = [specs; { ...
            'videoFolder','Output folder','folder'; ...
            'mouseID','Mouse ID','text'; ...
            'outFileBase','Output file base','text'}];
        if selectedMode=="IMMEDIATE"
            specs = [specs; {'maxPresses','Selected presses limit (Inf = off)','limit'}];
            taskDescription.Text = 'deliverWaterImmediatelyAfterEveryPress_selectLevers_unified.m: a selected-lever press earns a pulse.';
        elseif selectedMode=="OMISSION"
            specs = [specs; {'omissionIntervalSec','Required withhold time (s)','number'; ...
                'resetDelaySec','Pause after a press (s)','number'; ...
                'interTrialDelaySec','Pause after a reward (s)','number'; ...
                'buzzerSeconds','Buzzer duration (s)','number'; ...
                'buzzerFrequencyHz','Buzzer frequency (Hz)','number'}];
            taskDescription.Text = 'Each selected-lever press restarts withholding. Stop at the earned reward limit or final time limit, whichever comes first.';
        elseif selectedMode=="CRF"
            specs = [specs; {'interTrialSeconds','Pause after reward pulse (s)','number'; ...
                'buzzerSeconds','Arming buzzer duration (s)','number'; ...
                'buzzerFrequencyHz','Buzzer frequency (Hz)','number'}];
            taskDescription.Text = 'Each buzzer immediately arms the selected lever. The first fresh active press earns immediate water; the next buzzer follows the reward pulse and pause.';
        elseif selectedMode=="RI"
            specs = [specs; {'riMeanIntervalSeconds','Mean arming wait (s)','number'; ...
                'trialSeconds','Maximum trial duration (s)','number'; ...
                'interTrialSeconds','Pause after trial / pulse (s)','number'; ...
                'buzzerSeconds','Trial-start buzzer duration (s)','number'; ...
                'buzzerFrequencyHz','Buzzer frequency (Hz)','number'; ...
                'randomSeed','Random seed (blank = new)','seed'}];
            taskDescription.Text = 'Trial-start buzzer; silent arming with a constant hazard. The first fresh active-lever press after arming earns immediate water.';
        elseif selectedMode=="VI"
            specs = [specs; {'viIntervalSec','Cycle duration (s)','number'; ...
                'viToneSeconds','Earned-press tone duration (s)','number'; ...
                'viToneFrequencyHz','Tone frequency (Hz)','number'; ...
                'viRewardDelaySec','Delay from earned press to water (s)','number'; ...
                'viTimeoutSec','Press timeout (s; 0 = off)','number'; ...
                'randomSeed','Random seed (blank = new)','seed'}];
            taskDescription.Text = 'Free-running cycles with uniform availability within each cycle. The first active press after availability starts the tone and reward delay.';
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
        specs = [specs; {'maxWaterDeliveries','Reward limit (Inf = off)','limit'; ...
            'readyTimeout','Session handshake timeout (s)','number'; ...
            'ackTimeout','Session reply timeout (s)','number'}];
        if selectedMode=="OMISSION"
            specs{strcmp(specs(:,1),'maxWaterDeliveries'),2} = 'Earned reward limit (Inf = off)';
        end
        if ismember(selectedMode,["TRIAL","WINDOW","RI"])
            specs = [specs; {'serialStallGraceSeconds','Serial stall grace (s)','number'}];
        end
        parameterGrid = uigridlayout(parameterPanel,[size(specs,1) 3]);
        parameterGrid.ColumnWidth = {205,'1x',34}; parameterGrid.RowHeight = repmat({28},1,size(specs,1));
        parameterGrid.Padding = [6 6 6 6]; parameterGrid.Scrollable = 'on';
        for k=1:size(specs,1)
            name = specs{k,1}; type = specs{k,3};
            place(uilabel(parameterGrid,'Text',specs{k,2}),k,1);
            if strcmp(type,'summary')
                windowSummary = uilabel(parameterGrid,'Text','','WordWrap','on','Tag','windowSummary');
                place(windowSummary,k,[2 3]);
                parameterGrid.RowHeight{k} = 50;
                continue;
            elseif strcmp(type,'preset')
                component = uidropdown(parameterGrid, ...
                    'Items',{'Custom','VI60 (60% active)','VI80 (80% active)'}, ...
                    'ItemsData',{'Custom','VI60','VI80'},'Value',char(current.windowPreset), ...
                    'ValueChangedFcn',@windowPresetChanged);
            elseif strcmp(type,'levers')
                component = uidropdown(parameterGrid,'Items',{'BOTH','LEVER1','LEVER2'},'Value',char(current.activeLevers));
            elseif strcmp(type,'number') || strcmp(type,'window')
                value = fieldValue(name);
                component = uieditfield(parameterGrid,'numeric','Value',value,'Limits',[0 Inf]);
            else
                value = fieldValue(name);
                if strcmp(type,'seed') && isempty(value), value = ""; end
                component = uieditfield(parameterGrid,'text','Value',char(string(value)));
            end
            component.Tag = name;
            if selectedMode=="OMISSION"
                if strcmp(name,'activeLevers')
                    component.Tooltip = 'Only selected-lever presses reset withholding. Inactive-lever presses are recorded without resetting it.';
                elseif strcmp(name,'sessionMinutes')
                    component.Tooltip = 'Final elapsed session cutoff. Presses restart withholding but never extend this cutoff.';
                elseif strcmp(name,'maxWaterDeliveries')
                    component.Tooltip = 'Count earned reward pulses only; presses and reset attempts do not count. Inf disables this cap.';
                elseif strcmp(name,'resetDelaySec')
                    component.Tooltip = 'Use 0 to restart the withholding clock immediately after a selected-lever press.';
                elseif strcmp(name,'omissionIntervalSec')
                    component.Tooltip = 'Press-free interval needed for each reward. Pulse duration and reward pauses add to total session time.';
                end
            elseif selectedMode=="CRF"
                if strcmp(name,'interTrialSeconds')
                    component.Tooltip = 'Minimum pause after the water pulse closes. Saving and readout can extend it before the next buzzer and re-arming.';
                elseif strcmp(name,'activeLevers')
                    component.Tooltip = 'The first fresh selected-lever press earns immediate water. Inactive presses during availability are recorded without earning reward.';
                elseif strcmp(name,'buzzerSeconds')
                    component.Tooltip = 'Buzzer sounds at each re-arming. The lever is available from buzzer onset, including while the tone is still playing.';
                end
            elseif selectedMode=="RI"
                if strcmp(name,'riMeanIntervalSeconds')
                    component.Tooltip = 'Mean of an exponential arming wait: constant conditional arming probability. Earlier presses never reset this wait.';
                elseif strcmp(name,'trialSeconds')
                    component.Tooltip = 'Trial ends without reward at this cap. A sampled wait beyond the cap never arms; the cap never forces arming.';
                elseif strcmp(name,'activeLevers')
                    component.Tooltip = 'Only the first fresh selected-lever press at or after arming earns water. Inactive presses are recorded without changing the schedule.';
                end
            end
            if strcmp(name,'mouseID')
                component.ValueChangedFcn = @mouseIDChanged;
            elseif strcmp(name,'activeLevers')
                component.ValueChangedFcn = @activeLeverChanged;
            elseif selectedMode=="WINDOW" && (strcmp(name,'trialSeconds') || strcmp(type,'window'))
                component.ValueChangedFcn = @windowTimingChanged;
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
        updateWindowSummary();
        updateMouseLookup(false);
    end
    function record = newLookupRecord(id)
        record = struct('Enabled',logical(useMouseCSV.Value),'CSVFile',string(mouseCSVFile.Value), ...
            'SourceFile',"",'MouseID',strtrim(string(id)),'Found',false, ...
            'MatchedMouseID',"",'SuggestedLever',"",'CSVRow',NaN,'Applied',false, ...
            'SelectionSource',"Manual",'Status',"Disabled",'Error',"",'LookupAt',NaT);
    end
    function browseMouseCSVFile(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        [name,folder] = uigetfile({'*.csv','Mouse-to-lever CSV (*.csv)'},'Choose mouse lever assignments');
        if isequal(name,0) || ~isvalid(fig) || closeRequested, return; end
        mouseCSVFile.Value = fullfile(folder,name);
        updateMouseLookup(true);
    end
    function mouseCSVChanged(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        updateMouseLookup(true); updateAvailability();
    end
    function lookupMouseNow(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        updateMouseLookup(true);
    end
    function mouseIDChanged(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        updateMouseLookup(false);
    end
    function activeLeverChanged(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy || applyingMouseLookup, return; end
        mouseLookup.Applied = false; mouseLookup.SelectionSource = "Manual";
        if useMouseCSV.Value && mouseLookup.Found
            mouseLookup.Status = "ManualOverride";
            mouseCSVStatus.Text = sprintf('Manual override: %s (CSV suggests %s).', ...
                fields.activeLevers.Value,mouseLookup.SuggestedLever);
        else
            mouseCSVStatus.Text = 'Active lever selected manually.';
        end
    end
    function updateMouseLookup(force)
        if ~isvalid(fig) || closeRequested || running || setupBusy, return; end
        if ~isfield(fields,'mouseID') || ~isfield(fields,'activeLevers')
            if useMouseCSV.Value, mouseCSVStatus.Text = 'Select a task, then enter the mouse ID.';
            else, mouseCSVStatus.Text = 'Manual lever selection.'; end
            return;
        end
        id = strtrim(string(fields.mouseID.Value));
        key = lower(id); filename = strtrim(string(mouseCSVFile.Value));
        if ~force && lookupWasEnabled==useMouseCSV.Value && ...
                lookupProcessedID==key && lookupProcessedFile==filename
            restoreMouseLookupStatus();
            return;
        end
        lookupProcessedID = key; lookupProcessedFile = filename; lookupWasEnabled = useMouseCSV.Value;
        mouseLookup = newLookupRecord(id);
        if ~useMouseCSV.Value
            mouseCSVStatus.Text = 'CSV lookup off; current lever selection is unchanged.'; return;
        end
        mouseLookup.Status = "Pending";
        if filename=="", mouseCSVStatus.Text = 'Choose a CSV file to enable mouse lookup.'; return; end
        if id=="", mouseCSVStatus.Text = 'Enter a mouse ID to look up its active lever.'; return; end
        try
            found = lookupMouseLever(filename,id);
            if ~isvalid(fig) || closeRequested, return; end
            mouseLookup.LookupAt = datetime('now'); mouseLookup.SourceFile = found.SourceFile;
            mouseLookup.Found = found.Found; mouseLookup.MatchedMouseID = found.MatchedMouseID;
            mouseLookup.CSVRow = found.Row; mouseLookup.SuggestedLever = found.ActiveLever;
            if isfield(found,'FileModified'), mouseLookup.FileModified = found.FileModified; end
            if found.Found
                applyingMouseLookup = true;
                fields.activeLevers.Value = char(found.ActiveLever);
                applyingMouseLookup = false;
                mouseLookup.Applied = true; mouseLookup.SelectionSource = "CSV";
                mouseLookup.Status = "Matched";
                mouseCSVStatus.Text = sprintf('CSV match: %s -> %s.',found.MatchedMouseID,found.ActiveLever);
                appendLog(mouseCSVStatus.Text);
            else
                mouseLookup.Status = "NotFound";
                mouseCSVStatus.Text = sprintf('No CSV match for %s; lever unchanged. Select it manually.',id);
                appendLog(mouseCSVStatus.Text);
            end
        catch err
            applyingMouseLookup = false;
            if ~isvalid(fig) || closeRequested, return; end
            mouseLookup.Found = false; mouseLookup.Applied = false;
            mouseLookup.SelectionSource = "Manual"; mouseLookup.Status = "Error";
            mouseLookup.Error = string(err.message);
            mouseCSVStatus.Text = 'CSV lookup failed; lever unchanged. '+string(err.message);
            appendLog(mouseCSVStatus.Text);
        end
    end
    function restoreMouseLookupStatus()
        if mouseLookup.Status=="ManualOverride"
            mouseCSVStatus.Text = sprintf('Manual override: %s (CSV suggests %s).', ...
                fields.activeLevers.Value,mouseLookup.SuggestedLever);
        elseif mouseLookup.Status=="Matched"
            mouseCSVStatus.Text = sprintf('CSV match: %s -> %s.', ...
                mouseLookup.MatchedMouseID,mouseLookup.SuggestedLever);
        elseif mouseLookup.Status=="NotFound"
            mouseCSVStatus.Text = sprintf('No CSV match for %s; lever unchanged. Select it manually.', ...
                mouseLookup.MouseID);
        elseif mouseLookup.Status=="Error"
            mouseCSVStatus.Text = 'CSV lookup failed; lever unchanged. '+mouseLookup.Error;
        elseif ~useMouseCSV.Value
            mouseCSVStatus.Text = 'CSV lookup off; current lever selection is unchanged.';
        elseif strlength(strtrim(string(mouseCSVFile.Value)))==0
            mouseCSVStatus.Text = 'Choose a CSV file to enable mouse lookup.';
        else
            mouseCSVStatus.Text = 'Enter a mouse ID to look up its active lever.';
        end
    end
    function windowPresetChanged(~,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy || updatingWindow, return; end
        applySelectedWindowPreset();
    end
    function windowTimingChanged(source,~)
        if ~isvalid(fig) || closeRequested || running || setupBusy || updatingWindow, return; end
        if strcmp(source.Tag,'trialSeconds') && string(fields.windowPreset.Value)~="Custom"
            applySelectedWindowPreset();
        else
            fields.windowPreset.Value = 'Custom';
            updateWindowSummary(); updateAvailability();
        end
    end
    function applySelectedWindowPreset()
        updatingWindow = true;
        try
            name = string(fields.windowPreset.Value);
            if name~="Custom"
                preset = leverWindowPreset(name,fields.trialSeconds.Value);
                fields.trialSeconds.Value = preset.trialSeconds;
                fields.windowStartMin.Value = preset.windowStartRangeSeconds(1);
                fields.windowStartMax.Value = preset.windowStartRangeSeconds(2);
                fields.windowLengthMin.Value = preset.activeWindowLengthRangeSeconds(1);
                fields.windowLengthMax.Value = preset.activeWindowLengthRangeSeconds(2);
            end
            updateWindowSummary();
        catch err
            windowValid = false;
            windowSummary.Text = err.message; windowSummary.FontColor = [0.7 0 0];
        end
        updatingWindow = false; updateAvailability();
    end
    function updateWindowSummary()
        windowValid = true;
        if selectedMode~="WINDOW" || isempty(windowSummary), return; end
        trialMs = round(1000*fields.trialSeconds.Value);
        values = round(1000*[fields.windowStartMin.Value fields.windowStartMax.Value ...
            fields.windowLengthMin.Value fields.windowLengthMax.Value]);
        windowValid = isfinite(trialMs) && trialMs>=1 && trialMs<=3600000 && ...
            all(isfinite(values)) && values(1)>=0 && values(2)>=values(1) && ...
            values(3)>=1 && values(4)>=values(3) && values(2)+values(4)<=trialMs;
        if ~windowValid
            windowSummary.Text = 'Latest onset + longest active duration must fit inside the trial.';
            windowSummary.FontColor = [0.7 0 0]; return;
        end
        percent = 100*values(3:4)/trialMs;
        if values(3)==values(4)
            windowSummary.Text = sprintf('%g s active in %g s (%g%%); onset %g-%g s.', ...
                values(3)/1000,trialMs/1000,percent(1),values(1)/1000,values(2)/1000);
        else
            windowSummary.Text = sprintf('%g-%g s active in %g s (%g-%g%%); onset %g-%g s.', ...
                values(3)/1000,values(4)/1000,trialMs/1000,percent(1),percent(2),values(1)/1000,values(2)/1000);
        end
        windowSummary.FontColor = [0 0.35 0.2];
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
        settings = current; settings.taskMode = selectedMode;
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
            elseif strcmp(name,'mouseID')
                settings.mouseID = strtrim(string(value));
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
        settings.postSessionTransfers = transferConfig;
        settings.mouseLeverLookup = mouseLookup;
        settings.mouseLeverLookup.FinalLever = settings.activeLevers;
        if settings.mouseLeverLookup.Applied && settings.activeLevers~=settings.mouseLeverLookup.SuggestedLever
            settings.mouseLeverLookup.Applied = false;
            settings.mouseLeverLookup.SelectionSource = "Manual";
            settings.mouseLeverLookup.Status = "ManualOverride";
        end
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
        if transferIsRunning(), return; end
        try verifySessionFiles(guiFolder); catch err
            appendLog("Session files: "+string(err.message));
            uialert(fig,err.message,'GUI files unavailable'); return;
        end
        updateMouseLookup(false);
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
        completedSession = [];
        try
            [results,events,session] = runLeverTaskSession(settings);
            completedSession = session;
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
        if ~isempty(completedSession), launchAfterSavedSession(completedSession); end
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
        if ~isempty(transferWindow) && isvalid(transferWindow), delete(transferWindow); end
        if isvalid(fig), delete(fig); end
    end
    function deletedWindow(~,~)
        % DeleteFcn is also a fallback for programmatic delete/close-all.
        closeRequested = true; stopRequested = true;
        stopPolling();
        if ~isempty(transferWindow) && isvalid(transferWindow), delete(transferWindow); end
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
