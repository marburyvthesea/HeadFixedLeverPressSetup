function yes = isLeverBridgeDiagnostic(line)
% Recognize the known ESP USB-bridge BCD diagnostic, never protocol errors.
% Example: E (254792) TUSB:BCD: Unknown Condition
% Only this complete known message is accepted. Call on one line at a time;
% READY, ERROR,... and arbitrary text must still reach the protocol parser.
yes = false;
if isstring(line)
    if ~isscalar(line) || ismissing(line), return; end
    line = char(line);
elseif ~ischar(line) || (~isempty(line) && ~isrow(line))
    return;
end
if isempty(line) || any(line==char(10) | line==char(13)), return; end
% ESP logging may wrap severity/message text with ANSI color reset codes.
line = regexprep(line,'\x1B\[[0-9;]*m','');
line = strtrim(line);
yes = ~isempty(regexp(line, ...
    '^E[ \t]+\([0-9]+\)[ \t]+TUSB:[ \t]*BCD:[ \t]*Unknown[ \t]*Condition$', ...
    'once'));
end
