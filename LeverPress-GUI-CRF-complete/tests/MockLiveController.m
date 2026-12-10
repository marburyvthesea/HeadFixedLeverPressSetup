classdef MockLiveController < handle
    % Explicitly fake serial endpoint; the test factory refuses physical ports.
    properties
        Rx = uint8([])
        Mode = "IMMEDIATE"
        OmissionMs = 1000
        Retained = false
        RetainedAcknowledged = false
        OutputRoot = ""
        Scenario = "BASIC"
        OmissionRewardLimit = NaN
        OmissionSessionMs = NaN
        SupportsVi = true
        Started = false
        RetainedMode = "TRIAL"
    end
    properties (Dependent)
        NumBytesAvailable
    end
    methods
        function obj = MockLiveController(root,retained,scenario)
            obj.OutputRoot = string(root); obj.Retained = retained;
            if nargin>=3, obj.Scenario = string(scenario); end
            if obj.Scenario=="OLD_VI", obj.SupportsVi = false; end
            if obj.Scenario=="RETAINED_RI", obj.RetainedMode = "RI"; end
            if obj.Scenario=="RETAINED_CRF", obj.RetainedMode = "CRF"; end
        end
        function n = get.NumBytesAvailable(obj), n = numel(obj.Rx); end
        function configureTerminator(~,~), end
        function setDTR(~,~), end
        function flush(obj,varargin), obj.Rx = uint8([]); end
        function bytes = read(obj,n,kind)
            assert(strcmp(kind,'uint8') && n<=numel(obj.Rx));
            bytes = obj.Rx(1:n); obj.Rx(1:n) = [];
        end
        function writeline(obj,line)
            global LEVER_LIVE_TEST_LOG
            line = string(line); t = split(line,",");
            LEVER_LIVE_TEST_LOG.Commands(end+1,1) = line;
            switch t(1)
                case "STOP"
                    if obj.Mode=="VI" && obj.Started
                        obj.reply("VI_REWARD_CANCELLED,9,5,9182");
                        obj.reply("VI_END,5,9282,9,4,3,1");
                    end
                    obj.Started = false;
                    obj.reply("ACK_STOP");
                case "GET_CAPABILITIES"
                    obj.reply("CAPABILITIES,GUI1,250");
                case "GET_BATCH"
                    if ~obj.Retained, obj.reply("BATCH_EMPTY");
                    else, obj.reply("BATCH_READY,9,2,0,1,1,"+string(double(obj.RetainedAcknowledged))); end
                case "GET_META"
                    assert(t(2)=="9");
                    if ismember(obj.RetainedMode,["RI","CRF"]), obj.reply("META,9,500,600");
                    else, obj.reply("META,9,500,1500"); end
                case "GET_COUNTS", assert(t(2)=="9"); obj.reply("COUNTS,9,1,1,1");
                case "GET_WINDOW"
                    assert(t(2)=="9");
                    if obj.RetainedMode=="CRF", obj.reply("WINDOW,9,0,0");
                    elseif obj.RetainedMode=="RI", obj.reply("WINDOW,9,50,1000");
                    else, obj.reply("WINDOW,9,0,1000"); end
                case "GET_CONTEXT", assert(t(2)=="9"); obj.reply("CONTEXT,9,"+obj.RetainedMode+",LEVER2,250");
                case "GET_PRESS", assert(t(2)=="9" && t(3)=="1"); obj.reply("PRESS_DATA,9,1,0,201");
                case "ACK_BATCH"
                    assert(t(2)=="9");
                    files = dir(fullfile(obj.OutputRoot,'**','recovered_device_trial_9.mat'));
                    assert(numel(files)==1,'Retained data was ACKed before recovery MAT was finalized.');
                    saved = load(fullfile(files(1).folder,files(1).name));
                    assert(height(saved.pressEvents)==2 && saved.snapshot.Trial==9);
                    assert(saved.snapshot.TaskMode==obj.RetainedMode);
                    if obj.RetainedMode=="RI"
                        assert(saved.results.HarvestOffsetMs==100 && saved.results.CollectionLatencyMs==50);
                    elseif obj.RetainedMode=="CRF"
                        assert(saved.results.HarvestOffsetMs==100 && saved.results.CollectionLatencyMs==100);
                        assert(saved.results.ArmedFromOnset && saved.snapshot.WindowEndMs==0);
                    end
                    assert(contains(saved.Provenance,"unknown"));
                    obj.RetainedAcknowledged = true;
                    LEVER_LIVE_TEST_LOG.RecoveryAcknowledged = true;
                    obj.reply("ACK_BATCH,9");
                case "SET_TASK"
                    assert(~obj.Retained || obj.RetainedAcknowledged,'Reconfiguration would overwrite unACKed data.');
                    if t(2)=="VI" && ~obj.SupportsVi
                        obj.reply("ERROR,INVALID_TASK"); return;
                    end
                    obj.Mode = t(2); obj.reply("ACK_TASK,"+obj.Mode);
                case "SET_ACTIVE", obj.reply("ACK_ACTIVE,"+t(2));
                case "SET_PRESS_LOG", obj.reply("ACK_PRESS_LOG,"+t(2));
                case "SET_OMISSION"
                    obj.OmissionMs = str2double(t(2)); obj.reply("ACK_OMISSION,"+join(t(2:end),","));
                case "SET_OMISSION_LIMITS"
                    if obj.Scenario=="OLD_FIRMWARE"
                        obj.reply("ERROR,UNKNOWN_COMMAND");
                    else
                        assert(numel(t)==3 && obj.Mode=="OMISSION");
                        obj.OmissionRewardLimit = str2double(t(2));
                        obj.OmissionSessionMs = str2double(t(3));
                        obj.reply("ACK_OMISSION_LIMITS,"+join(t(2:end),","));
                    end
                case "SET_VI"
                    assert(numel(t)==7 && obj.Mode=="VI");
                    obj.reply("ACK_VI,"+join(t(2:end),","));
                case "START"
                    obj.reply("E (254792) TUSB:BCD: Unknown Condition");
                    obj.reply("ACK_START"); obj.Started = true;
                    if obj.Mode=="VI"
                        % Fixture generated from the shared controller's VI mode.
                        obj.reply("VI_CYCLE,1,1000,1844");
                        obj.reply("VI_PRESS,1,2,EARLY,1,1922");
                        obj.reply("VI_PRESS,2,1,UNSELECTED,1,2844");
                        obj.reply("VI_PRESS,3,2,REWARD,1,2849");
                        obj.reply("VI_PRESS,4,2,LATE,1,2879");
                        obj.reply("VI_CYCLE,2,3000,1828");
                        obj.reply("VI_REWARD,1,3,1,2849,3149");
                        obj.reply("VI_CYCLE,3,5000,1696");
                        obj.reply("VI_PRESS,5,2,REWARD,3,6900");
                        obj.reply("VI_CYCLE,4,7000,834");
                        obj.reply("VI_REWARD,2,5,3,6900,7200");
                        obj.reply("VI_PRESS,6,2,EARLY,4,7833");
                        obj.reply("VI_PRESS,7,2,REWARD,4,7834");
                        obj.reply("VI_REWARD,3,7,4,7834,8134");
                        obj.reply("VI_CYCLE,5,9000,180");
                        obj.reply("VI_PRESS,8,1,UNSELECTED,5,9181");
                        obj.reply("VI_PRESS,9,2,REWARD,5,9182");
                    elseif obj.Mode=="IMMEDIATE"
                        obj.reply("PRESS,1,2,1,1000");
                        obj.reply("PRESS,2,1,0,1100");
                        obj.reply("PRESS,3,2,1,1200");
                    elseif obj.Scenario=="REWARD100"
                        % More than 100 resetting presses must not finish the
                        % session. Only the later 100 earned rewards do so.
                        for id=1:105
                            startMs = 1000+(id-1)*200;
                            obj.resetInterval(id,startMs);
                        end
                        for reward=1:100
                            id = 105+reward; startMs = 22000+(reward-1)*(obj.OmissionMs+250);
                            obj.reply("INTERVAL_START,"+id+","+startMs);
                            obj.reply("REWARD,"+id);
                            obj.reply("INTERVAL_END,"+id+",REWARD,0");
                        end
                        obj.reply("OMISSION_STOP,REWARD_LIMIT"); obj.reply("ACK_STOP");
                    elseif obj.Scenario=="TIME_LIMIT"
                        obj.resetInterval(1,1000); obj.resetInterval(2,1200);
                        obj.reply("INTERVAL_START,3,1400");
                        obj.reply("OMISSION_PRESS,3,1,1500");
                        obj.reply("INTERVAL_END,3,ABORT,1");
                        obj.reply("OMISSION_STOP,TIME_LIMIT"); obj.reply("ACK_STOP");
                    else
                        obj.reply("INTERVAL_START,1,1000");
                        obj.reply("OMISSION_PRESS,1,1,1100");
                        obj.reply("OMISSION_PRESS,1,2,1200");
                        obj.reply("LEVER_PRESS,1,2,1200");
                        obj.reply("INTERVAL_RESET,1");
                        obj.reply("INTERVAL_END,1,RESET,2");
                        obj.reply("INTERVAL_START,2,2000");
                        obj.reply("OMISSION_PRESS,2,1,2100");
                        obj.reply("REWARD,2");
                        obj.reply("INTERVAL_END,2,REWARD,1");
                        obj.reply("OMISSION_STOP,REWARD_LIMIT"); obj.reply("ACK_STOP");
                    end
                otherwise
                    error('Unexpected live fixture command: %s',line);
            end
        end
        function delete(~)
            global LEVER_LIVE_TEST_LOG
            if isstruct(LEVER_LIVE_TEST_LOG), LEVER_LIVE_TEST_LOG.Deleted = true; end
        end
    end
    methods (Access=private)
        function resetInterval(obj,id,startMs)
            obj.reply("INTERVAL_START,"+id+","+startMs);
            obj.reply("OMISSION_PRESS,"+id+",2,"+(startMs+100));
            obj.reply("LEVER_PRESS,"+id+",2,"+(startMs+100));
            obj.reply("INTERVAL_RESET,"+id);
            obj.reply("INTERVAL_END,"+id+",RESET,1");
        end
        function reply(obj,line)
            obj.Rx = [obj.Rx uint8(char(string(line))) uint8(13) uint8(10)];
        end
    end
end
