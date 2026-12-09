function info = lookupMouseLever(csvFile,mouseID)
% Read-only, exact mouse-ID lookup for the optional GUI lever assignment.
% Headers: MouseID (or Mouse), ActiveLever (or ActiveLevers/Lever).
% IDs are text, including leading zeros; matching ignores case/outer spaces.
% Identical duplicate assignments use their first data row. Conflicts fail.
csvFile = strtrim(string(csvFile)); mouseID = strtrim(string(mouseID));
if ~isscalar(csvFile) || ismissing(csvFile) || strlength(csvFile)==0
    error('LeverGUI:CSVFile','Choose one mouse-to-lever CSV file.');
end
if ~isscalar(mouseID) || ismissing(mouseID)
    error('LeverGUI:MouseID','Enter one mouse ID.');
end
if ~isfile(csvFile)
    error('LeverGUI:CSVFile','Mouse-to-lever CSV does not exist: %s',csvFile);
end
[ok,attributes] = fileattrib(char(csvFile));
if ok && isscalar(attributes), csvFile = string(attributes.Name); end
try
    options = detectImportOptions(csvFile,'FileType','text','Delimiter',',', ...
        'VariableNamingRule','preserve','TextType','string');
    % Import the header as text too, so duplicate headers cannot be hidden by
    % readtable's automatic variable-name uniquification.
    options.VariableNamesLine = 0; options.DataLines = [1 Inf];
    options = setvartype(options,options.VariableNames,'string');
    assignments = readtable(csvFile,options);
catch readError
    error('LeverGUI:CSVRead','Cannot read mouse-to-lever CSV %s: %s',csvFile,readError.message);
end
if height(assignments)==0
    error('LeverGUI:CSVColumns','CSV needs a header row with MouseID and ActiveLever.');
end
headers = regexprep(lower(strtrim(string(assignments{1,:}))),'[^a-z0-9]','');
assignments(1,:) = [];
idColumn = find(ismember(headers,["mouseid","mouse"]));
leverColumn = find(ismember(headers,["activelever","activelevers","lever"]));
if numel(idColumn)~=1 || numel(leverColumn)~=1
    error('LeverGUI:CSVColumns', ...
        'CSV needs exactly one MouseID column and one ActiveLever column.');
end
ids = strtrim(string(assignments{:,idColumn}));
levers = upper(strtrim(string(assignments{:,leverColumn})));
if any(ismissing(ids) | strlength(ids)==0)
    error('LeverGUI:CSVMouseID','Every CSV data row must have a mouse ID.');
end
levers(levers=="1") = "LEVER1"; levers(levers=="2") = "LEVER2";
if any(ismissing(levers) | ~ismember(levers,["LEVER1","LEVER2","BOTH"]))
    error('LeverGUI:CSVLever','CSV lever values must be LEVER1, LEVER2, BOTH, 1 or 2.');
end
keys = lower(ids);
[orderedIDs,order] = sort(keys); orderedLevers = levers(order);
conflict = find(orderedIDs(2:end)==orderedIDs(1:end-1) & ...
    orderedLevers(2:end)~=orderedLevers(1:end-1),1);
if ~isempty(conflict)
    error('LeverGUI:CSVConflict','Conflicting CSV lever assignments for mouse %s.',orderedIDs(conflict));
end
modified = NaT;
details = dir(char(csvFile));
if isscalar(details), modified = datetime(details.datenum,'ConvertFrom','datenum'); end
info = struct('Found',false,'MouseID',mouseID,'ActiveLever',"", ...
    'SourceFile',csvFile,'MatchedMouseID',"",'Row',NaN,'FileModified',modified);
if strlength(mouseID)==0, return; end
row = find(keys==lower(mouseID),1);
if isempty(row), return; end
info.Found = true; info.ActiveLever = levers(row);
info.MatchedMouseID = ids(row); info.Row = double(row);
end
