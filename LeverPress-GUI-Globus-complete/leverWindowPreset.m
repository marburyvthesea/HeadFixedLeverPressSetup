function settings = leverWindowPreset(name,trialSeconds)
% Active-time presets in the lab's VI60/VI80 naming convention.
% Resolve in integer milliseconds so onset + duration fits the whole trial.
name = upper(strtrim(string(name)));
assert(isscalar(name) && ismember(name,["VI60","VI80"]),'Choose VI60 or VI80.');
validateattributes(trialSeconds,{'numeric'},{'scalar','real','finite','>=',0.001,'<=',3600});
trialMs = round(1000*double(trialSeconds));
if name=="VI60", fraction = 0.6; else, fraction = 0.8; end
activeMs = max(1,min(trialMs,round(fraction*trialMs)));
settings = struct('windowPreset',name,'trialSeconds',trialMs/1000, ...
    'windowStartRangeSeconds',[0 (trialMs-activeMs)/1000], ...
    'activeWindowLengthRangeSeconds',[activeMs activeMs]/1000);
end
