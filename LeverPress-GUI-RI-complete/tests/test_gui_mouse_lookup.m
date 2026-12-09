function test_gui_mouse_lookup
% MATLAB UI smoke test of optional CSV selection. No hardware or camera I/O.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
folder = tempname; mkdir(folder);
file = fullfile(folder,'mouse_levers.csv');
writeCSV(file,["MouseID,ActiveLever";"m1,LEVER1";"m2,LEVER2"]);
fig = leverTaskGUI;
cleanup = onCleanup(@() closeFixture(fig,oldPath,folder)); %#ok<NASGU>
fig.Visible = 'off';
selectValue(fig,'taskMode','WINDOW');
assert(~getValue(fig,'useMouseLeverCSV'),'CSV lookup must be optional and off initially.');
selectValue(fig,'activeLevers','BOTH');
selectValue(fig,'mouseID','m1');
assertLever(fig,'BOTH');
selectValue(fig,'mouseLeverCSVFile',file);
selectValue(fig,'useMouseLeverCSV',true);
assertLever(fig,'LEVER1');
assert(statusContains(fig,'CSV match: m1 -> LEVER1'));
% A manual override survives task changes and equivalent ID spellings.
selectValue(fig,'activeLevers','LEVER2');
assert(statusContains(fig,'Manual override'));
selectValue(fig,'taskMode','');
selectValue(fig,'taskMode','TRIAL');
assertLever(fig,'LEVER2');
selectValue(fig,'mouseID',' M1 ');
assertLever(fig,'LEVER2');
assert(statusContains(fig,'Manual override'));
% Unknown IDs preserve the current choice; genuinely new IDs apply the CSV.
selectValue(fig,'mouseID','unknown');
assertLever(fig,'LEVER2'); assert(statusContains(fig,'No CSV match'));
selectValue(fig,'mouseID','m2');
assertLever(fig,'LEVER2'); assert(statusContains(fig,'CSV match: m2 -> LEVER2'));
selectValue(fig,'activeLevers','LEVER1');
button = byTag(fig,'lookupMouseLever'); callback = button.ButtonPushedFcn; callback(button,[]);
assertLever(fig,'LEVER2');
% Disabling lookup never restores or replaces the current lever choice.
selectValue(fig,'useMouseLeverCSV',false);
selectValue(fig,'mouseID','m1');
assertLever(fig,'LEVER2');
selectValue(fig,'useMouseLeverCSV',true);
assertLever(fig,'LEVER1');
% Errors report their cause without changing the task's current active lever.
invalidFile = fullfile(folder,'invalid.csv');
writeCSV(invalidFile,["MouseID,ActiveLever";"m1,UNKNOWN"]);
selectValue(fig,'mouseLeverCSVFile',invalidFile);
assertLever(fig,'LEVER1'); assert(statusContains(fig,'CSV lookup failed'));
selectValue(fig,'mouseLeverCSVFile',fullfile(folder,'missing.csv'));
assertLever(fig,'LEVER1'); assert(statusContains(fig,'CSV lookup failed'));
fprintf('GUI optional CSV selection, manual override and failure smoke checks passed.\n');
end
function selectValue(fig,tag,value)
component = byTag(fig,tag); component.Value = value;
callback = component.ValueChangedFcn;
assert(isa(callback,'function_handle'),'Missing change callback for %s.',tag);
callback(component,[]);
end
function value = getValue(fig,tag)
component = byTag(fig,tag); value = component.Value;
end
function assertLever(fig,expected)
assert(string(getValue(fig,'activeLevers'))==expected,'Unexpected active lever selection.');
end
function component = byTag(fig,tag)
component = findall(fig,'Tag',tag);
assert(isscalar(component),'Expected one UI component tagged %s.',tag);
end
function yes = statusContains(fig,text)
component = byTag(fig,'mouseLeverCSVStatus');
yes = contains(string(component.Text),text);
end
function writeCSV(file,lines)
fid = fopen(file,'w'); assert(fid>=0);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
for line=lines(:)', fprintf(fid,'%s\n',char(line)); end
end
function closeFixture(fig,oldPath,folder)
if isvalid(fig), delete(fig); end
path(oldPath);
if isfolder(folder), rmdir(folder,'s'); end
end
