function test_gui_interval_modes
% MATLAB UI smoke check only: no connection, acquisition, camera, or transfer.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
fig = leverTaskGUI;
restore = onCleanup(@() closeFixture(fig,oldPath)); %#ok<NASGU>
fig.Visible = 'off';
task = byTag(fig,'taskMode');
assert(all(ismember(["IMMEDIATE","TRIAL","WINDOW","OMISSION","RI","VI"],string(task.ItemsData))));
assert(string(task.Value)=="");
assert(isscalar(byTag(fig,'useMouseLeverCSV')) && isscalar(byTag(fig,'globusTransfers')));

task.Value = 'RI'; changed(task);
assert(value(fig,'riMeanIntervalSeconds')==30 && value(fig,'trialSeconds')==120);
assert(strlength(string(value(fig,'randomSeed')))==0);
assert(isempty(findall(fig,'Tag','windowPreset')), ...
    'RI must not use the random-active-window preset controls.');
assert(isscalar(byTag(fig,'serialStallGraceSeconds')));
active = byTag(fig,'activeLevers');
assert(all(ismember(["LEVER1","LEVER2","BOTH"],string(active.Items))));
for lever = ["LEVER1","LEVER2","BOTH"]
    active.Value = char(lever); changed(active);
    assert(string(active.Value)==lever);
end
setValue(fig,'sessionMinutes',45);

task.Value = 'VI'; changed(task);
assert(value(fig,'sessionMinutes')==60, ...
    'VI starts with its independent 60-minute default.');
assert(value(fig,'viIntervalSec')==30 && value(fig,'viRewardDelaySec')==1);
assert(value(fig,'viToneSeconds')==1 && value(fig,'viToneFrequencyHz')==8000);
assert(value(fig,'viTimeoutSec')==0 && string(value(fig,'activeLevers'))=="BOTH");
assert(isempty(findall(fig,'Tag','trialSeconds')), ...
    'VI cycles must not expose RI/full-trial duration controls.');
setValue(fig,'sessionMinutes',70);

task.Value = 'OMISSION'; changed(task);
assert(value(fig,'sessionMinutes')==45, ...
    'VI session length must not replace the other tasks'' chosen final cutoff.');
assert(value(fig,'omissionIntervalSec')==15 && value(fig,'resetDelaySec')==0);
assert(str2double(value(fig,'maxWaterDeliveries'))==100);
assert(string(value(fig,'activeLevers'))=="BOTH");

for mode = ["RI","TRIAL","WINDOW","IMMEDIATE"]
    task.Value = char(mode); changed(task);
    assert(isinf(str2double(value(fig,'maxWaterDeliveries'))), ...
        'The omission cap must not carry into %s.',mode);
    assert(string(value(fig,'activeLevers'))=="BOTH");
    assert(value(fig,'sessionMinutes')==45);
end
task.Value = 'WINDOW'; changed(task);
assert(isscalar(byTag(fig,'windowPreset')), ...
    'Random active-window VI60/VI80 presets must remain available.');
task.Value = 'VI'; changed(task);
assert(value(fig,'sessionMinutes')==70,'A chosen VI duration must survive task changes.');
fprintf('GUI RI/VI controls, lever selection and existing-feature isolation checks passed.\n');
end
function component = byTag(fig,name)
component = findall(fig,'Tag',name);
assert(isscalar(component),'Expected exactly one input tagged %s.',name);
end
function result = value(fig,name)
component = byTag(fig,name); result = component.Value;
end
function setValue(fig,name,result)
component = byTag(fig,name); component.Value = result;
end
function changed(component)
callback = component.ValueChangedFcn;
assert(isa(callback,'function_handle'),'Tested input requires a change callback.');
callback(component,[]);
end
function closeFixture(fig,oldPath)
if isvalid(fig), delete(fig); end
path(oldPath);
end
