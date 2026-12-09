function test_globus_launcher
% Hardware-free command checks; runtime fake scripts only on Unix with a JVM.
% No SSH server, Globus account, endpoint or real sync script is contacted.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
restore = onCleanup(@() path(oldPath)); %#ok<NASGU>
c = leverGlobusDefaults(); c.sshAddress = "johnmarshall@MacBook.local";
[argv,body] = buildLeverGlobusCommand(c,"BOTH");
assert(strcmp(argv{1},'ssh') && any(strcmp(argv,'BatchMode=yes')));
assert(strcmp(argv{end-1},'johnmarshall@MacBook.local'));
assert(contains(string(argv{end})," -lc "));
assert(contains(body," && ") && contains(body,"sync_2p_room_to_fsmresfiles.sh"));
[~,one] = buildLeverGlobusCommand(c,"ROOM_TO_FSM");
assert(~contains(one,"sync_fsmresfiles_to_quest.sh"));
[~,two] = buildLeverGlobusCommand(c,"FSM_TO_QUEST");
assert(~contains(two,"sync_2p_room_to_fsmresfiles.sh"));
for invalid = ["jma819","-oProxyCommand=bad","person@host other","person@host;touch_bad"]
    bad = c; bad.sshAddress = invalid;
    expectFailure(@() buildLeverGlobusCommand(bad,"BOTH"));
end
bad = c; bad.scriptRoomToFSM = "x"+newline+"bad";
expectFailure(@() buildLeverGlobusCommand(bad,"BOTH"));
expectFailure(@() buildLeverGlobusCommand(c,"UNKNOWN"));
bad = c; bad.autoSelection = "UNKNOWN";
expectFailure(@() buildLeverGlobusCommand(bad,"BOTH"));
bad = c; bad.autoRunAfterSession = NaN;
expectFailure(@() buildLeverGlobusCommand(bad,"BOTH"));
bad = c; bad.sshPort = 70000;
expectFailure(@() buildLeverGlobusCommand(bad,"BOTH"));
if isunix && isfile('/bin/bash') && usejava('jvm')
    checkFakeProcesses();
else
    fprintf('Skipping Unix fake-process checks on this platform. Command validation completed.\n');
end
fprintf('Globus launcher command validation checks passed. No real transfers were run.\n');
end
function checkFakeProcesses()
folder = tempname; mkdir(folder);
cleanup = onCleanup(@() rmdir(folder,'s')); %#ok<NASGU>
marker = fullfile(folder,'order.txt');
first = fullfile(folder,"first ' literal $(printf SHOULD_STAY_LITERAL).sh");
second = fullfile(folder,'-second script.sh');
writeScript(first,["printf 'one\n' >> "+quote(marker); "exit 0"]);
writeScript(second,["printf 'two\n' >> "+quote(marker); "exit 0"]);
c = leverGlobusDefaults(); c.mode = "LOCAL"; c.extraPath = "";
c.scriptRoomToFSM = first; c.scriptFSMToQuest = second;
job = startLeverGlobusTransfer(c,"BOTH",folder); state = await(job);
assert(state.ExitCode==0 && state.Status=="SUCCEEDED");
assert(string(fileread(marker))=="one"+newline+"two"+newline);
assert(contains(job.readLog(12000),"LeverPress script launcher"));
assert(isfile(job.ManifestFile));
% A failing first script prevents the second; its exit code is retained.
delete(marker); writeScript(first,["printf 'one\n' >> "+quote(marker); "exit 7"]);
job = startLeverGlobusTransfer(c,"BOTH",folder); state = await(job);
assert(state.ExitCode==7 && state.Status=="FAILED");
assert(string(fileread(marker))=="one"+newline);
% Both paths are checked before the first script starts.
delete(marker); c.scriptFSMToQuest = fullfile(folder,'missing.sh');
job = startLeverGlobusTransfer(c,"BOTH",folder); state = await(job);
assert(state.ExitCode==66 && ~isfile(marker));
end
function state = await(job)
clock = tic;
while true
    state = job.poll(); if state.Finished, return; end
    if toc(clock)>10
        job.cancel(); error('Fake script did not finish within the test deadline.');
    end
    pause(0.02);
end
end
function writeScript(file,lines)
fid = fopen(file,'w'); assert(fid>=0);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
for line=lines(:)', fprintf(fid,'%s\n',char(line)); end
end
function text = quote(value)
text = string([char(39) char(value) char(39)]);
end
function expectFailure(action)
failed = false;
try action(); catch, failed = true; end
assert(failed,'Invalid transfer configuration should fail before process launch.');
end
