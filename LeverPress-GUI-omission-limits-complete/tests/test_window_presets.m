function test_window_presets
% MATLAB-only checks of preset calculations; no GUI, Arduino, or camera.
% From the repository root: addpath('tests'); test_window_presets

names = ["VI60","VI80"];
inputs = [15;30;0.001;0.002;0.003;0.004;0.005;1.001;1.0016;3600];
% Calculations use the rounded total milliseconds, including fractional input.
expected = [15000 9000 12000; ...
            30000 18000 24000; ...
                1    1     1; ...
                2    1     2; ...
                3    2     2; ...
                4    2     3; ...
                5    3     4; ...
             1001  601   801; ...
             1002  601   802; ...
          3600000 2160000 2880000];
for row = 1:numel(inputs)
    for column = 1:numel(names)
        checkPreset(names(column),inputs(row),expected(row,1),expected(row,column+1));
    end
end

normalized = leverWindowPreset(" vi60 ",15);
assert(normalized.windowPreset=="VI60" && ...
    isequal(normalized.activeWindowLengthRangeSeconds,[9 9]), ...
    'Preset labels should normalize case and whitespace.');
badNames = {"Custom","VI20","",["VI60","VI80"]};
for k = 1:numel(badNames)
    expectFailure(@() leverWindowPreset(badNames{k},15),'Invalid preset name');
end
badDurations = {[],[15 30],NaN,Inf,-Inf,0,-1,0.0009,3600.0001,1+1i,"15"};
for k = 1:numel(badDurations)
    expectFailure(@() leverWindowPreset("VI60",badDurations{k}),'Invalid trial duration');
end
fprintf('Window preset percentage, rounding, bounds and validation checks passed.\n');
end

function checkPreset(name,inputSeconds,totalMs,activeMs)
c = leverWindowPreset(name,inputSeconds);
assert(isstruct(c) && isscalar(c),'Preset must return one settings structure.');
required = {'windowPreset','trialSeconds','windowStartRangeSeconds','activeWindowLengthRangeSeconds'};
assert(all(isfield(c,required)),'Preset settings fields are missing.');
assert(isequal(string(c.windowPreset),name),'Preset label does not match its calculation.');
assert(isscalar(c.trialSeconds) && abs(c.trialSeconds-totalMs/1000)<=eps(totalMs/1000), ...
    'Preset did not retain the rounded total trial duration.');
assert(isequal(size(c.windowStartRangeSeconds),[1 2]) && ...
    isequal(size(c.activeWindowLengthRangeSeconds),[1 2]),'Preset ranges must be row pairs.');
onsetMs = round(1000*double(c.windowStartRangeSeconds));
lengthMs = round(1000*double(c.activeWindowLengthRangeSeconds));
assert(isequal(onsetMs,[0 totalMs-activeMs]),'Incorrect randomized onset bounds.');
assert(isequal(lengthMs,[activeMs activeMs]),'Incorrect fixed active duration.');
assert(activeMs>=1 && onsetMs(2)>=0 && onsetMs(2)+lengthMs(2)==totalMs, ...
    'Preset window must fit the full trial at its latest onset.');
end

function expectFailure(action,description)
failed = false;
try
    action();
catch
    failed = true;
end
assert(failed,'%s should be rejected.',description);
end
