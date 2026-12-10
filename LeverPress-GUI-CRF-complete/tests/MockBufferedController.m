classdef MockBufferedController < handle
    % STOP/config/BATCH-only board fixture. It never opens a physical port.
    properties
        Rx = uint8([])
        TaskMode = "TRIAL"
        ActiveLevers = "LEVER2"
        TrialMs = 1000
        WindowStartMs = 0
        WindowEndMs = 1000
        PulseMs = 250
        Trial = 0
        HasBatch = false
        BatchAcknowledged = false
        FailureCommand = ""
        CheckpointRoot = ""
        Timeout = 1
        Port = "MOCK_PORT"
        UserData = []
        Retained = false
        SupportsRi = true
        SupportsCrf = true
        PauseMs = 0
        DelayBatchSeconds = 0
        BatchReplyPending = false
        BatchReplyClock = []
        WaitForPress = false
        Aborted = false
    end
    properties (Dependent)
        NumBytesAvailable
    end
    methods
        function obj = MockBufferedController(root,failureCommand,retained,retainedMode)
            obj.CheckpointRoot = string(root);
            if nargin>1, obj.FailureCommand = string(failureCommand); end
            if nargin>2 && retained
                obj.Retained = true; obj.HasBatch = true; obj.Trial = 9; obj.TaskMode = "RI";
                if nargin>3, obj.TaskMode = string(retainedMode); end
            end
        end
        function count = get.NumBytesAvailable(obj)
            if obj.BatchReplyPending && toc(obj.BatchReplyClock)>=obj.DelayBatchSeconds
                obj.BatchReplyPending = false; obj.batchHeader();
            end
            count = numel(obj.Rx);
        end
        function configureTerminator(~,~)
        end
        function setDTR(~,~)
        end
        function flush(obj,varargin)
            obj.Rx = uint8([]);
        end
        function bytes = read(obj,count,kind)
            assert(strcmp(kind,'uint8') && count<=numel(obj.Rx));
            bytes = obj.Rx(1:count); obj.Rx(1:count) = [];
        end
        function write(obj,bytes,kind)
            assert(strcmp(kind,'uint8'));
            obj.writeline(string(strtrim(char(bytes(:)'))));
        end
        function writeline(obj,line)
            global LEVER_BATCH_TEST_LOG
            line = string(line); fields = split(line,","); kind = fields(1);
            LEVER_BATCH_TEST_LOG.Commands(end+1,1) = line;
            if strlength(obj.FailureCommand)>0 && kind==obj.FailureCommand
                obj.reply("ERROR,INJECTED_READOUT_FAILURE"); return;
            end
            switch kind
                case "STOP"
                    LEVER_BATCH_TEST_LOG.StopCommands = LEVER_BATCH_TEST_LOG.StopCommands+1;
                    if obj.WaitForPress && obj.Trial>0
                        obj.Aborted = true; obj.BatchReplyPending = false;
                    end
                    obj.reply("ACK_STOP");
                case "GET_BATCH"
                    if ~obj.HasBatch
                        obj.reply("BATCH_EMPTY");
                    elseif obj.WaitForPress && ~obj.Aborted
                        % A CRF pull can remain silent indefinitely until a press or STOP.
                        return;
                    elseif obj.DelayBatchSeconds>0 && ~obj.Retained && ~obj.Aborted
                        obj.BatchReplyClock = tic; obj.BatchReplyPending = true;
                    else
                        obj.batchHeader();
                    end
                case "SET_TASK"
                    assert(~obj.Retained,'Reconfiguration must not discard a retained batch.');
                    if fields(2)=="RI" && ~obj.SupportsRi
                        obj.reply("ERROR,INVALID_TASK"); return;
                    end
                    if fields(2)=="CRF" && ~obj.SupportsCrf
                        obj.reply("ERROR,INVALID_TASK"); return;
                    end
                    obj.HasBatch = false;
                    obj.TaskMode = fields(2); obj.reply("ACK_TASK,"+fields(2));
                case "SET_ACTIVE"
                    obj.ActiveLevers = fields(2); obj.reply("ACK_ACTIVE,"+fields(2));
                case "SET_TRIAL"
                    obj.TrialMs = str2double(fields(2));
                    obj.WindowStartMs = 0; obj.WindowEndMs = obj.TrialMs;
                    obj.reply("ACK_TRIAL,"+join(fields(2:end),","));
                case "SET_WINDOW"
                    obj.WindowStartMs = str2double(fields(2));
                    obj.WindowEndMs = obj.WindowStartMs+str2double(fields(4));
                    obj.reply("ACK_WINDOW,"+join(fields(2:end),","));
                case "SET_RI"
                    assert(obj.TaskMode=="RI" && str2double(fields(2))<=obj.TrialMs);
                    obj.WindowStartMs = 50; obj.WindowEndMs = obj.TrialMs;
                    obj.reply("ACK_RI,"+join(fields(2:end),","));
                case "SET_CRF"
                    assert(obj.TaskMode=="CRF" && numel(fields)==4);
                    obj.PauseMs = str2double(fields(2));
                    obj.WindowStartMs = 0; obj.WindowEndMs = 0;
                    obj.reply("ACK_CRF,"+join(fields(2:end),","));
                case "SET_PRESS_LOG"
                    assert(fields(2)=="BATCH");
                    obj.reply(sprintf('ACK_PRESS_LOG,BATCH,1024,%d',obj.PulseMs));
                case "START"
                    obj.Trial = 1; obj.HasBatch = true; obj.BatchAcknowledged = false; obj.Aborted = false;
                    obj.reply("E (254792) TUSB:BCD: Unknown Condition");
                    obj.reply("ACK_START");
                case "CONTINUE"
                    assert(obj.BatchAcknowledged,'CONTINUE preceded durable checkpoint and ACK.');
                    last = obj.Trial; obj.Trial = obj.Trial+1; obj.BatchAcknowledged = false;
                    obj.reply("ACK_CONTINUE,"+string(last));
                case "GET_META"
                    obj.checkTrial(fields);
                    if obj.TaskMode=="CRF"
                        start = (obj.Trial-1)*(100+obj.PulseMs+obj.PauseMs)+1000;
                    else
                        start = (obj.Trial-1)*(obj.TrialMs+1000)+1000;
                    end
                    % RI ends at its collecting press, not the full trial cap.
                    if obj.Aborted, finish = start+200;
                    elseif ismember(obj.TaskMode,["RI","CRF"]), finish = start+100;
                    else, finish = start+obj.TrialMs; end
                    obj.reply(sprintf('META,%d,%d,%d',obj.Trial,start,finish));
                case "GET_COUNTS"
                    obj.checkTrial(fields);
                    if obj.Aborted, obj.reply(sprintf('COUNTS,%d,0,0,0',obj.Trial));
                    else, obj.reply(sprintf('COUNTS,%d,1,1,1',obj.Trial)); end
                case "GET_WINDOW"
                    obj.checkTrial(fields);
                    if obj.TaskMode=="CRF", arm = 0; cap = 0;
                    elseif obj.Retained, arm = 50; cap = obj.WindowEndMs;
                    else, arm = obj.WindowStartMs; cap = obj.WindowEndMs; end
                    obj.reply(sprintf('WINDOW,%d,%d,%d',obj.Trial,arm,cap));
                case "GET_CONTEXT"
                    obj.checkTrial(fields);
                    obj.reply(sprintf('CONTEXT,%d,%s,%s,%d',obj.Trial,obj.TaskMode,obj.ActiveLevers,obj.PulseMs));
                case "GET_PRESS"
                    obj.checkTrial(fields); assert(str2double(fields(3))==1);
                    obj.reply(sprintf('PRESS_DATA,%d,1,0,201',obj.Trial));
                case "ACK_BATCH"
                    obj.checkTrial(fields);
                    if obj.Retained
                        files = dir(fullfile(obj.CheckpointRoot,'**','recovered_device_trial_9.mat'));
                        assert(numel(files)==1,'Retained batch was ACKed before its recovery MAT was finalized.');
                        recovered = load(fullfile(files(1).folder,files(1).name));
                        assert(recovered.snapshot.TaskMode==obj.TaskMode && recovered.snapshot.Trial==9);
                        assert(height(recovered.pressEvents)==2 && recovered.results.WaterDelivered==1);
                        assert(recovered.results.HarvestOffsetMs==100);
                        if obj.TaskMode=="CRF"
                            assert(recovered.results.CollectionLatencyMs==100 && recovered.results.ArmedFromOnset);
                        else
                            assert(recovered.results.CollectionLatencyMs==50);
                        end
                        obj.Retained = false; obj.BatchAcknowledged = true;
                        obj.reply("ACK_BATCH,9"); return;
                    end
                    % Exercise the actual runner's durable-save-before-ACK contract.
                    files = dir(fullfile(obj.CheckpointRoot,'**','*_batch.mat'));
                    assert(numel(files)==1,'ACK_BATCH sent without one finalized MAT checkpoint.');
                    saved = load(fullfile(files(1).folder,files(1).name));
                    assert(height(saved.results)==obj.Trial,'Trial structs did not accumulate before ACK.');
                    expectedPressRows = 2*obj.Trial-2*double(obj.Aborted);
                    assert(height(saved.pressEvents)==expectedPressRows,'Press rows were not checkpointed before ACK.');
                    assert(numel(saved.trialBatches)==obj.Trial && numel(saved.trialInfo)==obj.Trial, ...
                        'Snapshot/info structures were not checkpointed.');
                    assert(numel(saved.session.AcknowledgedTrials)==obj.Trial-1, ...
                        'Checkpoint must be finalized before this trial is acknowledged.');
                    LEVER_BATCH_TEST_LOG.CheckpointTrials(end+1,1) = obj.Trial;
                    LEVER_BATCH_TEST_LOG.CheckpointRows(end+1,1) = height(saved.results);
                    LEVER_BATCH_TEST_LOG.CheckpointPressRows(end+1,1) = height(saved.pressEvents);
                    LEVER_BATCH_TEST_LOG.AcknowledgedTrials(end+1,1) = obj.Trial;
                    obj.BatchAcknowledged = true;
                    obj.reply("ACK_BATCH,"+string(obj.Trial));
                otherwise
                    error('Unexpected command in test fixture: %s',line);
            end
        end
        function delete(~)
            global LEVER_BATCH_TEST_LOG
            if isstruct(LEVER_BATCH_TEST_LOG) && isfield(LEVER_BATCH_TEST_LOG,'SerialDeleted')
                LEVER_BATCH_TEST_LOG.SerialDeleted = true;
            end
        end
    end
    methods (Access=private)
        function batchHeader(obj)
            if obj.Aborted
                obj.reply(sprintf('BATCH_READY,%d,0,0,0,0,%d',obj.Trial,obj.BatchAcknowledged));
            else
                obj.reply(sprintf('BATCH_READY,%d,2,0,1,1,%d',obj.Trial,obj.BatchAcknowledged));
            end
        end
        function reply(obj,line)
            obj.Rx = [obj.Rx uint8(char(string(line))) uint8(13) uint8(10)];
        end
        function checkTrial(obj,fields)
            assert(obj.HasBatch && str2double(fields(2))==obj.Trial,'Wrong requested device trial.');
        end
    end
end
