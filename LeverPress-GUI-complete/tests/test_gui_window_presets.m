function test_gui_window_presets
% MATLAB UI smoke test. No Connect/Start/preview action or physical I/O.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
fig = leverTaskGUI;
restore = onCleanup(@() closeFixture(fig,oldPath)); %#ok<NASGU>
fig.Visible = 'off';
task = byTag(fig,'taskMode');
assert(string(task.Value)=="",'The GUI must begin with hardware checks and no task selected.');
task.Value = 'WINDOW'; changed(task);
active = byTag(fig,'activeLevers'); active.Value = 'LEVER1';
preset = byTag(fig,'windowPreset');
preset.Value = 'VI60'; changed(preset);
assert(getValue(fig,'trialSeconds')==15);
checkWindow(fig,0,6,9,9);
assert(summaryContains(fig,'9 s active in 15 s (60%)'));
preset.Value = 'VI80'; changed(preset);
checkWindow(fig,0,3,12,12);
assert(summaryContains(fig,'12 s active in 15 s (80%)'));
trial = byTag(fig,'trialSeconds'); trial.Value = 30; changed(trial);
checkWindow(fig,0,6,24,24);
assert(string(active.Value)=="LEVER1",'Window presets must not change the selected lever.');
manual = byTag(fig,'windowLengthMin'); manual.Value = 9; changed(manual);
assert(string(preset.Value)=="Custom",'Manual edits must clear the named preset.');
manual = byTag(fig,'windowLengthMax'); manual.Value = 9; changed(manual);
trial.Value = 60; changed(trial);
checkWindow(fig,0,6,9,9); % Custom timing is preserved when total time changes.
preset.Value = 'VI60'; changed(preset);
checkWindow(fig,0,24,36,36);
invalid = byTag(fig,'windowStartMax'); invalid.Value = 50; changed(invalid);
assert(string(preset.Value)=="Custom");
assert(summaryContains(fig,'Latest onset + longest active duration must fit inside the trial.'));
% Session handshake/reply settings and lever choice remain editable and
% follow the common inputs when switching between buffered task modes.
setValue(fig,'readyTimeout',7);
setValue(fig,'ackTimeout',3);
setValue(fig,'serialStallGraceSeconds',11);
task.Value = 'TRIAL'; changed(task);
assert(string(getValue(fig,'activeLevers'))=="LEVER1");
assert(getValue(fig,'readyTimeout')==7 && getValue(fig,'ackTimeout')==3);
assert(getValue(fig,'serialStallGraceSeconds')==11);
for mode = ["IMMEDIATE","OMISSION"]
    task.Value = char(mode); changed(task);
    lever = byTag(fig,'activeLevers');
    assert(all(ismember(["LEVER1","LEVER2","BOTH"],string(lever.Items))));
    assert(string(lever.Value)=="LEVER1");
end
task.Value = 'TRIAL'; changed(task);
assert(getValue(fig,'serialStallGraceSeconds')==11,'Hidden common timing settings must survive task switches.');
fprintf('GUI lever selection, preset scaling, custom timing and bounds smoke checks passed.\n');
end
function component = byTag(fig,name)
component = findall(fig,'Tag',name);
assert(isscalar(component),'Expected exactly one UI input tagged %s.',name);
end
function value = getValue(fig,name)
component = byTag(fig,name); value = component.Value;
end
function setValue(fig,name,value)
component = byTag(fig,name); component.Value = value;
end
function changed(component)
callback = component.ValueChangedFcn;
assert(isa(callback,'function_handle'),'The tested input must have a change callback.');
callback(component,[]);
end
function checkWindow(fig,startMin,startMax,lengthMin,lengthMax)
assert(getValue(fig,'windowStartMin')==startMin);
assert(getValue(fig,'windowStartMax')==startMax);
assert(getValue(fig,'windowLengthMin')==lengthMin);
assert(getValue(fig,'windowLengthMax')==lengthMax);
end
function found = summaryContains(fig,text)
labels = findall(fig,'Type','uilabel'); found = false;
for k=1:numel(labels)
    if any(contains(string(labels(k).Text),text)), found = true; return; end
end
end
function closeFixture(fig,oldPath)
if isvalid(fig), delete(fig); end
path(oldPath);
end
