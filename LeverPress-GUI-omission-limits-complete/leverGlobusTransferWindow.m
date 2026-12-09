function fig = leverGlobusTransferWindow(controller)
% Configure and monitor the optional script launcher; never starts on opening.
% The main GUI owns the configuration and job through these callbacks.
required = {'GetConfigFcn','SetConfigFcn','RunFcn','GetJobFcn','CanRunFcn'};
assert(isstruct(controller) && isscalar(controller),'Supply one transfer controller.');
for k=1:numel(required)
    assert(isfield(controller,required{k}) && isa(controller.(required{k}),'function_handle'), ...
        'Missing transfer controller callback: %s',required{k});
end
config = leverGlobusDefaults();
stored = controller.GetConfigFcn();
names = fieldnames(stored);
for k=1:numel(names), config.(names{k}) = stored.(names{k}); end
if ~isfield(config,'autoSelection'), config.autoSelection = "BOTH"; end
if ~isfield(config,'sshPort'), config.sshPort = 22; end
pollTimer = []; polling = false; closing = false;
lastLogFile = ""; lastLogText = "";
fig = uifigure('Name','Globus transfers','Position',[150 80 1080 870], ...
    'CloseRequestFcn',@closeWindow,'DeleteFcn',@deletedWindow);
layout = uigridlayout(fig,[5 1]);
layout.RowHeight = {68,'1x',36,48,220}; layout.Padding = [12 10 12 10];
layout.RowSpacing = 9;
intro = uilabel(layout,'Text', ...
    ['Run the existing scripts on the selected launcher. The New 2p Room Windows PC remains the data source. ' ...
     'Globus uses its existing login on that launcher (Northwestern NetID jma819). ' ...
     'SSH needs the Mac''s SSH address/account and noninteractive key authentication.'], ...
    'WordWrap','on'); place(intro,1,1);

settingsPanel = uipanel(layout,'Title','Launcher settings'); place(settingsPanel,2,1);
form = uigridlayout(settingsPanel,[11 3]);
form.RowHeight = {28,28,28,28,28,28,28,28,28,38,30};
form.ColumnWidth = {245,'1x',80}; form.Padding = [8 7 8 7]; form.Scrollable = 'on';
putLabel('Launch on',1);
mode = uidropdown(form,'Items',{'Mac through SSH','Local Bash on this computer'}, ...
    'ItemsData',{'SSH','LOCAL'},'Value',char(config.mode), ...
    'ValueChangedFcn',@modeChanged,'Tag','globusMode'); place(mode,1,[2 3]);
putLabel('Mac SSH address / port',2);
address = textInput(config.sshAddress,'globusSSHAddress'); place(address,2,2);
address.Placeholder = 'Mac login and host, e.g. johnmarshall@MacBook.local';
port = uieditfield(form,'numeric','Value',config.sshPort,'Limits',[1 65535], ...
    'RoundFractionalValues','on','ValueChangedFcn',@configChanged,'Tag','globusSSHPort'); place(port,2,3);
putLabel('SSH executable on this computer',3);
sshExecutable = textInput(config.sshExecutable,'globusSSHExecutable'); place(sshExecutable,3,[2 3]);
putLabel('SSH identity file (optional)',4);
identity = textInput(config.sshIdentityFile,'globusIdentityFile'); place(identity,4,2);
browseIdentity = uibutton(form,'Text','Browse...','ButtonPushedFcn',@chooseIdentity); place(browseIdentity,4,3);
putLabel('Bash executable on launcher',5);
bashExecutable = textInput(config.bashExecutable,'globusBashExecutable'); place(bashExecutable,5,[2 3]);
putLabel('New 2p Room -> FSMResfiles script',6);
roomScript = textInput(config.scriptRoomToFSM,'globusRoomScript'); place(roomScript,6,[2 3]);
putLabel('FSMResfiles -> Quest script',7);
questScript = textInput(config.scriptFSMToQuest,'globusQuestScript'); place(questScript,7,[2 3]);
putLabel('Additional PATH folders',8);
extraPath = textInput(config.extraPath,'globusExtraPath'); place(extraPath,8,[2 3]);
extraPath.Tooltip = 'Colon-separated folders on the launcher containing Globus or its dependencies.';
putLabel('Transfer sequence',9);
selection = uidropdown(form,'Items',{'Both scripts, in order','New 2p Room -> FSMResfiles only', ...
    'FSMResfiles -> Quest only'},'ItemsData',{'BOTH','ROOM_TO_FSM','FSM_TO_QUEST'}, ...
    'Value',char(config.autoSelection),'ValueChangedFcn',@configChanged, ...
    'Tag','globusSelection'); place(selection,9,[2 3]);
automatic = uicheckbox(form,'Text','Run this sequence automatically after a saved session', ...
    'Value',logical(config.autoRunAfterSession),'ValueChangedFcn',@configChanged, ...
    'Tag','globusAutomatic'); place(automatic,10,[1 3]);
configurationStatus = uilabel(form,'Text','Apply or Run saves these settings; opening this window runs nothing.', ...
    'WordWrap','on'); place(configurationStatus,11,[1 3]);

buttons = uigridlayout(layout,[1 4]); place(buttons,3,1);
buttons.ColumnWidth = {125,150,150,'1x'}; buttons.Padding = [0 0 0 0];
applyButton = uibutton(buttons,'Text','Apply settings','ButtonPushedFcn',@applyClicked,'Tag','applyGlobusSettings');
runButton = uibutton(buttons,'Text','Run selected scripts','ButtonPushedFcn',@runClicked,'Tag','runGlobusScripts');
stopButton = uibutton(buttons,'Text','Stop launcher','ButtonPushedFcn',@stopClicked,'Enable','off', ...
    'Tag','stopGlobusLauncher');
openLogButton = uibutton(buttons,'Text','Open log','ButtonPushedFcn',@openLog,'Enable','off');
statusLabel = uilabel(layout,'Text', ...
    'No launcher running. Keep Globus Connect Personal online on the source PC.', ...
    'WordWrap','on','Tag','globusJobStatus'); place(statusLabel,4,1);
logPanel = uipanel(layout,'Title','Launcher output'); place(logPanel,5,1);
logGrid = uigridlayout(logPanel,[3 1]); logGrid.RowHeight = {24,'1x',31};
logGrid.Padding = [5 4 5 4];
logPathLabel = uilabel(logGrid,'Text','Log: none','Interpreter','none'); place(logPathLabel,1,1);
logBox = uitextarea(logGrid,'Editable','off','Value',{'No script has been launched from this window.'}, ...
    'Tag','globusJobLog'); place(logBox,2,1);
closeHelp = uilabel(logGrid,'Text', ...
    ['Closing this window leaves an existing launcher running. Stop launcher does not cancel ' ...
     'Globus tasks already submitted to the service.'], 'WordWrap','on'); place(closeHelp,3,1);
controls = {mode,address,port,sshExecutable,identity,browseIdentity,bashExecutable,roomScript, ...
    questScript,extraPath,selection,automatic,applyButton};
pollTimer = timer('ExecutionMode','fixedSpacing','Period',1,'BusyMode','drop', ...
    'TimerFcn',@pollTick,'ErrorFcn',@pollFailed);
pollTick();
start(pollTimer);

    function place(component,row,column)
        component.Layout.Row = row; component.Layout.Column = column;
    end
    function putLabel(label,row)
        item = uilabel(form,'Text',label,'WordWrap','on'); place(item,row,1);
    end
    function item = textInput(value,tag)
        item = uieditfield(form,'text','Value',char(string(value)), ...
            'ValueChangedFcn',@configChanged,'Tag',tag);
    end
    function chosen = readForm()
        chosen = config;
        chosen.mode = string(mode.Value);
        chosen.sshAddress = strtrim(string(address.Value));
        chosen.sshPort = port.Value;
        chosen.sshExecutable = strtrim(string(sshExecutable.Value));
        chosen.sshIdentityFile = strtrim(string(identity.Value));
        chosen.bashExecutable = strtrim(string(bashExecutable.Value));
        chosen.scriptRoomToFSM = strtrim(string(roomScript.Value));
        chosen.scriptFSMToQuest = strtrim(string(questScript.Value));
        chosen.extraPath = strtrim(string(extraPath.Value));
        chosen.autoRunAfterSession = logical(automatic.Value);
        chosen.autoSelection = string(selection.Value);
    end
    function applyForm()
        chosen = readForm();
        controller.SetConfigFcn(chosen);
        config = chosen;
        configurationStatus.Text = 'Settings saved. Automatic transfers use the selected sequence.';
    end
    function applyClicked(~,~)
        if closing || ~isvalid(fig), return; end
        try applyForm(); catch err
            reportError(err,'Transfer settings');
        end
        pollTick();
    end
    function runClicked(~,~)
        if closing || ~isvalid(fig), return; end
        try
            assert(logical(controller.CanRunFcn()), ...
                'Wait until the session is saved and any current launcher finishes.');
            applyForm();
            controller.RunFcn(string(selection.Value));
            configurationStatus.Text = 'Launcher requested. Output is written to the log below.';
        catch err
            reportError(err,'Could not start scripts');
        end
        pollTick();
    end
    function stopClicked(~,~)
        if closing || ~isvalid(fig), return; end
        try
            job = controller.GetJobFcn();
            if ~isempty(job), job.cancel(); end
        catch err
            reportError(err,'Could not stop launcher');
        end
        pollTick();
    end
    function chooseIdentity(~,~)
        if closing || ~isvalid(fig), return; end
        [name,folder] = uigetfile({'*','SSH identity file'},'Choose SSH identity file');
        if isequal(name,0) || closing || ~isvalid(fig), return; end
        identity.Value = fullfile(folder,name);
        configurationStatus.Text = 'Identity path changed. Apply or Run to save it.';
    end
    function modeChanged(~,~)
        if closing || ~isvalid(fig), return; end
        configurationStatus.Text = 'Launcher mode changed. Apply or Run to save it.';
        pollTick();
    end
    function configChanged(~,~)
        if closing || ~isvalid(fig), return; end
        configurationStatus.Text = 'Changes pending. Click Apply settings or Run to save them.';
    end
    function openLog(~,~)
        if closing || ~isvalid(fig), return; end
        try
            assert(lastLogFile~="" && isfile(lastLogFile),'No launcher log is available yet.');
            edit(char(lastLogFile));
        catch err
            reportError(err,'Launcher log');
        end
    end
    function pollTick(varargin)
        if closing || polling || ~isvalid(fig), return; end
        polling = true; active = false;
        try
            job = controller.GetJobFcn();
            if isempty(job)
                statusLabel.Text = 'No launcher running. Keep Globus Connect Personal online on the source PC.';
            else
                state = job.poll(); active = logical(state.Running);
                lastLogFile = string(state.LogFile);
                logPathLabel.Text = char("Log: "+lastLogFile);
                text = string(job.readLog(12000));
                if text~=lastLogText
                    if strlength(text)==0, logBox.Value = {'Waiting for launcher output...'};
                    else, logBox.Value = cellstr(splitlines(text)); end
                    lastLogText = text;
                    try scroll(logBox,'bottom'); catch, end
                end
                if active
                    statusLabel.Text = 'Scripts are running. The GUI remains available; see the launcher log.';
                elseif string(state.Status)=="CANCELLED"
                    statusLabel.Text = 'Launcher stopped. Globus tasks already submitted may continue.';
                elseif double(state.ExitCode)==0
                    statusLabel.Text = 'Scripts finished (exit 0). Check Globus task status for transfer completion.';
                else
                    statusLabel.Text = sprintf('Scripts exited with code %g. See the log for details.',double(state.ExitCode));
                end
            end
            canRun = logical(controller.CanRunFcn());
            editable = ~active && canRun;
            for index=1:numel(controls), controls{index}.Enable = onoff(editable); end
            useSSH = string(mode.Value)=="SSH" && editable;
            address.Enable = onoff(useSSH); port.Enable = onoff(useSSH); sshExecutable.Enable = onoff(useSSH);
            identity.Enable = onoff(useSSH); browseIdentity.Enable = onoff(useSSH);
            runButton.Enable = onoff(canRun && ~active);
            stopButton.Enable = onoff(active);
            openLogButton.Enable = onoff(lastLogFile~="" && isfile(lastLogFile));
        catch err
            statusLabel.Text = ['Transfer status unavailable: ' err.message];
            runButton.Enable = 'off'; stopButton.Enable = onoff(active);
        end
        polling = false;
    end
    function pollFailed(~,event)
        if closing || ~isvalid(fig), return; end
        message = 'Transfer monitor stopped; the launcher may still be running.';
        try message = event.Data.Message; catch, end
        statusLabel.Text = message;
    end
    function reportError(err,title)
        if closing || ~isvalid(fig), return; end
        configurationStatus.Text = err.message;
        uialert(fig,err.message,title);
    end
    function value = onoff(yes)
        if yes, value = 'on'; else, value = 'off'; end
    end
    function stopTimer()
        previous = pollTimer; pollTimer = [];
        if ~isempty(previous)
            try stop(previous); catch, end
            try delete(previous); catch, end
        end
    end
    function closeWindow(~,~)
        closing = true; stopTimer();
        if isvalid(fig), delete(fig); end
    end
    function deletedWindow(~,~)
        closing = true; stopTimer();
    end
end
