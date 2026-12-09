function job = startLeverGlobusTransfer(config,selection,logFolder)
% Launch only when the user requests it and session files have been closed.
% Never contacts Globus itself; scripts retain endpoints, filters and login.
if nargin<3 || strlength(string(logFolder))==0
    logFolder = fullfile(tempdir,'LeverPress-Globus');
end
[argv,~,config] = buildLeverGlobusCommand(config,selection);
assert(usejava('jvm'),'The transfer launcher requires MATLAB with its Java VM.');
logFolder = string(logFolder);
assert(isscalar(logFolder) && ~ismissing(logFolder),'Choose one transfer log folder.');
[ok,message] = mkdir(logFolder); assert(ok,'Cannot create transfer log folder: %s',message);
stamp = string(datetime('now','Format','yyyyMMdd_HHmmss_SSS'));
[~,unique] = fileparts(tempname(char(logFolder)));
logFile = fullfile(logFolder,"globus_"+upper(string(selection))+"_"+stamp+"_"+string(unique)+".log");
job = LeverGlobusJob(argv,logFile,config,upper(string(selection)));
end
