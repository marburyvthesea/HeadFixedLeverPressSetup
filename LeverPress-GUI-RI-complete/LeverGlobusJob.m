classdef LeverGlobusJob < handle
    % Nonblocking local SSH/Bash launcher; cloud tasks may outlive the process.
    % Closing the GUI or releasing this object does not cancel a transfer.
    properties (SetAccess=private)
        LogFile
        ManifestFile
        StartedAt
        FinishedAt = NaT
        ExitCode = NaN
        Status = "RUNNING"
        Selection
        Config
        CancelRequested = false
    end
    properties (Access=private)
        Process = []
        Finalized = false
    end
    methods
        function obj = LeverGlobusJob(argv,logFile,config,selection)
            obj.LogFile = string(logFile); obj.ManifestFile = obj.LogFile+".json";
            obj.Config = config; obj.Selection = string(selection);
            obj.StartedAt = datetime('now');
            fid = fopen(obj.LogFile,'a','n','UTF-8');
            assert(fid>=0,'Cannot create transfer log: %s',obj.LogFile);
            fprintf(fid,'LeverPress script launcher\nStarted: %s\nMode: %s\nSelection: %s\n', ...
                char(obj.StartedAt),config.mode,obj.Selection);
            fprintf(fid,'Successful script exit does not prove asynchronous Globus task completion.\n\n');
            fclose(fid);
            list = javaObject('java.util.ArrayList');
            for k=1:numel(argv), list.add(javaObject('java.lang.String',argv{k})); end
            builder = javaObject('java.lang.ProcessBuilder',list);
            builder.redirectErrorStream(true);
            destination = javaObject('java.io.File',char(obj.LogFile));
            append = javaMethod('appendTo','java.lang.ProcessBuilder$Redirect',destination);
            builder.redirectOutput(append);
            try
                obj.Process = builder.start();
            catch err
                obj.Status = "FAILED"; obj.FinishedAt = datetime('now'); obj.Finalized = true;
                obj.appendLog("Could not start launcher: "+string(err.message));
                obj.saveManifest();
                rethrow(err);
            end
            try
                input = obj.Process.getOutputStream();
                input.close(); % GUI never supplies login/password input.
            catch inputError
                obj.appendLog("Launcher started; could not close its stdin: "+string(inputError.message));
            end
            obj.saveManifest();
        end
        function info = poll(obj)
            alive = false;
            if ~isempty(obj.Process), alive = obj.Process.isAlive(); end
            if ~alive && ~obj.Finalized
                obj.ExitCode = double(obj.Process.exitValue());
                obj.FinishedAt = datetime('now'); obj.Finalized = true;
                if obj.CancelRequested, obj.Status = "CANCELLED";
                elseif obj.ExitCode==0, obj.Status = "SUCCEEDED";
                else, obj.Status = "FAILED"; end
                obj.appendLog("Launcher finished: "+obj.Status+"; exit="+string(obj.ExitCode));
                obj.saveManifest();
            end
            info = struct('Running',logical(alive),'Finished',logical(~alive), ...
                'ExitCode',obj.ExitCode,'Status',obj.Status,'LogFile',obj.LogFile, ...
                'ManifestFile',obj.ManifestFile,'StartedAt',obj.StartedAt, ...
                'FinishedAt',obj.FinishedAt,'CancelRequested',obj.CancelRequested);
        end
        function text = readLog(obj,maxChars)
            if nargin<2, maxChars = 24000; end
            validateattributes(maxChars,{'numeric'},{'scalar','integer','positive','finite'});
            text = "";
            fid = fopen(obj.LogFile,'r'); if fid<0, return; end
            cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
            fseek(fid,0,'eof'); count = ftell(fid); start = max(0,count-maxChars);
            fseek(fid,start,'bof'); bytes = fread(fid,maxChars,'*uint8')';
            while ~isempty(bytes) && bytes(1)>=128 && bytes(1)<=191, bytes(1)=[]; end
            text = string(native2unicode(bytes,'UTF-8'));
        end
        function cancel(obj)
            info = obj.poll(); if info.Finished, return; end
            obj.CancelRequested = true;
            obj.appendLog("Stop requested for the local launcher. Submitted Globus tasks and child processes may continue.");
            obj.Process.destroy();
            if obj.Process.isAlive(), obj.Process.destroyForcibly(); end
            obj.poll();
        end
    end
    methods (Access=private)
        function appendLog(obj,message)
            fid = fopen(obj.LogFile,'a','n','UTF-8'); if fid<0, return; end
            cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
            fprintf(fid,'\n[%s] %s\n',char(datetime('now')),message);
        end
        function saveManifest(obj)
            payload = struct('Mode',obj.Config.mode,'Selection',obj.Selection, ...
                'StartedAt',string(obj.StartedAt),'FinishedAt',string(obj.FinishedAt), ...
                'Status',obj.Status,'ExitCode',obj.ExitCode,'LogFile',obj.LogFile, ...
                'CancelRequested',obj.CancelRequested,'Settings',obj.Config, ...
                'CompletionMeaning',"Local scripts exited; asynchronous Globus tasks may still be active");
            try
                fid = fopen(obj.ManifestFile,'w','n','UTF-8');
                if fid<0, return; end
                cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
                fprintf(fid,'%s\n',jsonencode(payload));
            catch err
                warning('LeverGlobus:Manifest','Could not save transfer metadata: %s',err.message);
            end
        end
    end
end
