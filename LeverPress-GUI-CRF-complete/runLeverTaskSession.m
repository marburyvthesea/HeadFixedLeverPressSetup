function [results,pressEvents,session] = runLeverTaskSession(settings)
% One settings-based entry point for the GUI and custom standalone calls.
assert(isstruct(settings) && isscalar(settings) && isfield(settings,'taskMode'), ...
    'Supply a scalar settings structure with a taskMode.');
mode = upper(string(settings.taskMode));
assert(isscalar(mode) && ismember(mode,["IMMEDIATE","TRIAL","WINDOW","OMISSION","VI","RI","CRF"]), ...
    'Unknown lever task.');
defaults = leverTaskDefaults(mode);
names = fieldnames(settings);
for k=1:numel(names), defaults.(names{k}) = settings.(names{k}); end
settings = defaults; settings.taskMode = mode;
if ismember(mode,["TRIAL","WINDOW","RI","CRF"])
    [results,pressEvents,session] = runBufferedLeverSession(settings);
else
    [results,pressEvents,session] = runLiveLeverSession(settings);
end
end

