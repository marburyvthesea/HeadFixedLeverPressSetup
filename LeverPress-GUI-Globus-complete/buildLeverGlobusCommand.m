function [argv,body,config] = buildLeverGlobusCommand(config,selection)
% Return a literal ProcessBuilder argv list, never a Windows shell command.
% Status means the scripts exited, not that an asynchronous Globus task ended.
defaults = leverGlobusDefaults();
assert(isstruct(config) && isscalar(config),'Supply one transfer settings structure.');
names = fieldnames(config);
assert(all(isfield(defaults,names)),'Unknown transfer setting.');
for k=1:numel(names), defaults.(names{k}) = config.(names{k}); end
config = defaults;
validateattributes(config.autoRunAfterSession,{'numeric','logical'},{'scalar'});
assert(ismember(config.autoRunAfterSession,[0 1]),'Auto-run must be true or false.');
config.autoRunAfterSession = logical(config.autoRunAfterSession);
config.autoSelection = upper(textValue(config.autoSelection,'Automatic transfer selection',false));
assert(ismember(config.autoSelection,["ROOM_TO_FSM","FSM_TO_QUEST","BOTH"]),'Invalid automatic transfer selection.');
validateattributes(config.sshPort,{'numeric'},{'scalar','real','integer','>=',1,'<=',65535});
for field = ["sshExecutable","sshAddress","sshIdentityFile","scriptRoomToFSM","scriptFSMToQuest"]
    config.(field) = textValue(config.(field),char(field),true);
end
selection = upper(strtrim(string(selection)));
assert(isscalar(selection) && ismember(selection,["ROOM_TO_FSM","FSM_TO_QUEST","BOTH"]), ...
    'Choose ROOM_TO_FSM, FSM_TO_QUEST or BOTH.');
config.mode = upper(textValue(config.mode,'mode',false));
if config.mode=="LOCAL_BASH", config.mode = "LOCAL"; end
assert(ismember(config.mode,["SSH","LOCAL"]),'Choose SSH or LOCAL execution.');
config.bashExecutable = textValue(config.bashExecutable,'Bash executable',false);
config.extraPath = textValue(config.extraPath,'Extra tool PATH',true);
if selection=="ROOM_TO_FSM"
    paths = textValue(config.scriptRoomToFSM,'Room to FSM script',false);
elseif selection=="FSM_TO_QUEST"
    paths = textValue(config.scriptFSMToQuest,'FSM to Quest script',false);
else
    paths = [textValue(config.scriptRoomToFSM,'Room to FSM script',false), ...
        textValue(config.scriptFSMToQuest,'FSM to Quest script',false)];
end
checks = strings(1,numel(paths)); commands = strings(1,numel(paths));
for k=1:numel(paths)
    checks(k) = "test -f "+posixQuote(paths(k))+" && test -r "+posixQuote(paths(k));
    commands(k) = posixQuote(config.bashExecutable)+" -- "+posixQuote(paths(k));
end
% Preflight both paths before starting either script. The script chain itself
% retains the user's && semantics: a nonzero first exit prevents the second.
body = "";
if config.extraPath~=""
    body = "export PATH="+posixQuote(config.extraPath)+":"+string(char(34))+"$PATH"+string(char(34))+newline;
end
body = body+"if ! ( "+join(checks," && ")+" ); then printf '%s\n' "+ ...
    posixQuote("A selected transfer script is missing or unreadable.")+" >&2; exit 66; fi"+newline+ ...
    join(commands," && ");
if config.mode=="SSH"
    config.sshExecutable = textValue(config.sshExecutable,'SSH executable',false);
    config.sshAddress = textValue(config.sshAddress,'Mac SSH address',false);
    address = char(config.sshAddress);
    pattern = '^[A-Za-z0-9_][A-Za-z0-9_.-]*@([A-Za-z0-9_][A-Za-z0-9_.-]*|\[[0-9A-Fa-f:.]+\])$';
    assert(~isempty(regexp(address,pattern,'once')), ...
        'Enter the Mac SSH address as user@host (not the Northwestern NetID alone).');
    config.sshIdentityFile = textValue(config.sshIdentityFile,'SSH identity file',true);
    argv = {char(config.sshExecutable),'-o','BatchMode=yes','-o','ConnectTimeout=10', ...
        '-p',sprintf('%d',config.sshPort)};
    if config.sshIdentityFile~=""
        assert(isfile(config.sshIdentityFile),'The SSH identity file must exist on this computer.');
        argv = [argv,{'-i',char(config.sshIdentityFile)}];
    end
    remote = posixQuote(config.bashExecutable)+" -lc "+posixQuote(body);
    argv = [argv,{'--',address,char(remote)}];
else
    argv = {char(config.bashExecutable),'-lc',char(body)};
end
end
function value = textValue(value,label,allowBlank)
assert(ischar(value) || isstring(value),'%s must be text.',label);
value = string(value);
assert(isscalar(value) && ~ismissing(value),'%s must be one text value.',label);
assert(~any(char(value)==char(0) | char(value)==char(10) | char(value)==char(13)), ...
    '%s cannot contain NUL or newline characters.',label);
assert(allowBlank || strlength(strtrim(value))>0,'%s is required.',label);
end
function quoted = posixQuote(value)
% Single quotes are closed, emitted as a quoted double-quote string, reopened.
quote = char(39); replacement = [quote char(34) quote char(34) quote];
quoted = string([quote strrep(char(value),quote,replacement) quote]);
end
