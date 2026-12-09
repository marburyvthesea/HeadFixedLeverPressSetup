function test_mouse_lever_lookup
% MATLAB-only CSV validation; no GUI, camera, or physical serial port.
root = fileparts(fileparts(mfilename('fullpath')));
oldPath = path; addpath(root);
folder = tempname; mkdir(folder);
cleanup = onCleanup(@() releaseFixture(oldPath,folder)); %#ok<NASGU>
file = fullfile(folder,'assignments.csv');
writeCSV(file,["MouseID,ActiveLever";"m1,LEVER1";"m10,LEVER2"; ...
    "m2,BOTH";"001,1";"002,2"]);
info = lookupMouseLever(file," M1 ");
assert(info.Found && info.ActiveLever=="LEVER1" && info.MatchedMouseID=="m1");
assert(info.MouseID=="M1" && info.Row==1 && isfile(info.SourceFile));
checkLever(file,"m10","LEVER2");
checkLever(file,"m2","BOTH");
checkLever(file,"001","LEVER1");
checkLever(file,"002","LEVER2");
missing = lookupMouseLever(file,"1");
assert(~missing.Found && missing.ActiveLever=="" && isnan(missing.Row));
missing = lookupMouseLever(file,"m");
assert(~missing.Found,'Mouse IDs must not use prefix matching.');
missing = lookupMouseLever(file,""); assert(~missing.Found);
before = fileread(file); lookupMouseLever(file,"m1");
assert(strcmp(before,fileread(file)),'Lookup must never rewrite the source CSV.');
writeCSV(file,["mouse_id,active_levers";"m1, lever2 "]);
checkLever(file,"m1","LEVER2");
writeCSV(file,["Mouse,Lever";"M1,1";" m1 ,LEVER1"]);
checkLever(file,"m1","LEVER1");
writeCSV(file,["MouseID,ActiveLever";"m1,LEVER1";"M1,LEVER2"]);
expectError(@() lookupMouseLever(file,"unknown"),'LeverGUI:CSVConflict');
writeCSV(file,["MouseID,ActiveLever";"m1,LEFT"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVLever');
writeCSV(file,["MouseID,ActiveLever";",LEVER1"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVMouseID');
writeCSV(file,["MouseID,ActiveLever";"m1,"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVLever');
writeCSV(file,["Subject,ActiveLever";"m1,LEVER1"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVColumns');
writeCSV(file,["MouseID,Mouse,Lever";"m1,m1,LEVER1"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVColumns');
writeCSV(file,["MouseID,Lever,ActiveLever";"m1,LEVER1,LEVER1"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVColumns');
writeCSV(file,["MouseID,MouseID,ActiveLever";"m1,m1,LEVER1"]);
expectError(@() lookupMouseLever(file,"m1"),'LeverGUI:CSVColumns');
expectError(@() lookupMouseLever(fullfile(folder,'missing.csv'),"m1"),'LeverGUI:CSVFile');
expectError(@() lookupMouseLever(file,["m1","m2"]),'LeverGUI:MouseID');
fprintf('Mouse-to-lever CSV matching, validation and read-only checks passed.\n');
end
function writeCSV(file,lines)
fid = fopen(file,'w'); assert(fid>=0);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
for line = lines(:)', fprintf(fid,'%s\n',char(line)); end
end
function checkLever(file,mouseID,expected)
info = lookupMouseLever(file,mouseID);
assert(info.Found && info.ActiveLever==expected);
end
function expectError(action,identifier)
try
    action();
catch err
    assert(strcmp(err.identifier,identifier),'Expected %s, got %s: %s',identifier,err.identifier,err.message);
    return;
end
error('Expected error %s was not raised.',identifier);
end
function releaseFixture(oldPath,folder)
path(oldPath);
if isfolder(folder), rmdir(folder,'s'); end
end
