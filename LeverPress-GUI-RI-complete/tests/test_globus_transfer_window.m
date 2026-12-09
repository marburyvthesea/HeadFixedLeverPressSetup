function test_globus_transfer_window
% MATLAB UI/controller checks only: no SSH, script, Globus, camera, or serial.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
state = containers.Map('KeyType','char','ValueType','any');
state('Config') = leverGlobusDefaults(); state('CanRun') = true;
state('Selections') = strings(0,1); state('Cancelled') = 0; state('Job') = [];
controller = struct('GetConfigFcn',@getConfig,'SetConfigFcn',@setConfig, ...
    'RunFcn',@runScripts,'GetJobFcn',@getJob,'CanRunFcn',@canRun);
fig = leverGlobusTransferWindow(controller);
cleanup = onCleanup(@() closeFixture(fig,oldPath)); %#ok<NASGU>
fig.Visible = 'off';
assert(isempty(state('Selections')),'Opening the transfer window must run nothing.');
mode = byTag(fig,'globusMode'); assert(string(mode.Value)=="SSH");
mode.Value = 'LOCAL'; changed(mode);
address = byTag(fig,'globusSSHAddress'); assert(strcmp(address.Enable,'off'));
sequence = byTag(fig,'globusSelection'); sequence.Value = 'ROOM_TO_FSM';
automatic = byTag(fig,'globusAutomatic'); automatic.Value = true;
apply = byTag(fig,'applyGlobusSettings'); pushed(apply);
saved = state('Config');
assert(saved.mode=="LOCAL" && saved.autoRunAfterSession && saved.autoSelection=="ROOM_TO_FSM");
assert(isempty(state('Selections')),'Applying automatic settings must not launch scripts immediately.');
run = byTag(fig,'runGlobusScripts'); pushed(run);
assert(isequal(state('Selections'),"ROOM_TO_FSM"));
fakeJob = struct('poll',@pollFake,'readLog',@(count) "Fake launcher output",'cancel',@cancelFake);
state('Job') = fakeJob;
pause(1.1); drawnow;
assert(strcmp(run.Enable,'off'));
stop = byTag(fig,'stopGlobusLauncher'); assert(strcmp(stop.Enable,'on'));
delete(fig);
assert(state('Cancelled')==0,'Closing the window must not cancel an existing launcher.');
fprintf('Transfer window/controller and close-without-cancel checks passed.\n');

    function config = getConfig(), config = state('Config'); end
    function setConfig(config), state('Config') = config; end
    function job = getJob(), job = state('Job'); end
    function yes = canRun(), yes = state('CanRun'); end
    function runScripts(selection)
        values = state('Selections'); values(end+1,1) = string(selection);
        state('Selections') = values; state('CanRun') = false;
    end
    function status = pollFake()
        status = struct('Running',true,'Finished',false,'ExitCode',NaN, ...
            'Status',"RUNNING",'LogFile',"not-a-real-log-file");
    end
    function cancelFake(), state('Cancelled') = state('Cancelled')+1; end
end
function component = byTag(fig,tag)
component = findall(fig,'Tag',tag); assert(isscalar(component));
end
function changed(component)
callback = component.ValueChangedFcn; callback(component,[]);
end
function pushed(component)
callback = component.ButtonPushedFcn; callback(component,[]);
end
function closeFixture(fig,oldPath)
if isvalid(fig), delete(fig); end
path(oldPath);
end
