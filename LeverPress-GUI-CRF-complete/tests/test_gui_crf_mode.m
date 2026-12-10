function test_gui_crf_mode
% MATLAB UI smoke check only: no serial connection, camera or transfer.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
fig = leverTaskGUI;
restore = onCleanup(@() closeFixture(fig,oldPath)); %#ok<NASGU>
fig.Visible = 'off';
task = byTag(fig,'taskMode');
assert(all(ismember(["IMMEDIATE","TRIAL","WINDOW","OMISSION","RI","VI","CRF"],string(task.ItemsData))));
task.Value = 'CRF'; changed(task);
assert(value(fig,'interTrialSeconds')==1 && value(fig,'buzzerSeconds')==0.5);
assert(value(fig,'buzzerFrequencyHz')==4000 && value(fig,'sessionMinutes')==40);
assert(str2double(value(fig,'maxWaterDeliveries'))==100);
assert(string(value(fig,'videoFolder'))=="D:\Data\JJM\HeadFixedLeverPress");
for name = ["trialSeconds","riMeanIntervalSeconds","randomSeed","maxPresses","windowPreset"]
    assert(isempty(findall(fig,'Tag',name)),'CRF must not show %s.',name);
end
assert(isscalar(byTag(fig,'useMouseLeverCSV')) && isscalar(byTag(fig,'globusTransfers')));
active = byTag(fig,'activeLevers');
assert(all(ismember(["LEVER1","LEVER2","BOTH"],string(active.Items))));
for lever = ["LEVER1","LEVER2","BOTH"]
    active.Value = char(lever); changed(active);
    assert(string(active.Value)==lever);
end
setValue(fig,'interTrialSeconds',2);
setValue(fig,'sessionMinutes',45);
task.Value = 'OMISSION'; changed(task);
assert(value(fig,'omissionIntervalSec')==15 && value(fig,'resetDelaySec')==0);
assert(str2double(value(fig,'maxWaterDeliveries'))==100);
assert(value(fig,'sessionMinutes')==45 && string(value(fig,'activeLevers'))=="BOTH");
task.Value = 'RI'; changed(task);
assert(value(fig,'riMeanIntervalSeconds')==15 && value(fig,'trialSeconds')==90);
assert(isinf(str2double(value(fig,'maxWaterDeliveries'))));
task.Value = 'WINDOW'; changed(task);
assert(isscalar(byTag(fig,'windowPreset')));
task.Value = 'CRF'; changed(task);
assert(value(fig,'interTrialSeconds')==1 && str2double(value(fig,'maxWaterDeliveries'))==100);
assert(value(fig,'sessionMinutes')==45 && string(value(fig,'activeLevers'))=="BOTH");
fprintf('GUI CRF controls, active-lever selection and mode isolation checks passed.\n');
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
