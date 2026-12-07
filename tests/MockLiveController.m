classdef MockLiveController < handle
    % Explicitly fake serial endpoint; the test factory refuses physical ports.
    properties
        Rx = uint8([])
        Mode = "IMMEDIATE"
        OmissionMs = 1000
        SupportsVi = true
        Started = false
        Retained = false
        RetainedAcknowledged = false
        OutputRoot = ""
    end
    properties (Dependent)
        NumBytesAvailable
    end
    methods
        function obj = MockLiveController(root,retained)
            obj.OutputRoot = string(root); obj.Retained = retained;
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
                        % Output of the actual sketch for STOP 100 ms after press 9.
                        obj.reply("VI_REWARD_CANCELLED,9,5,9182");
                        obj.reply("VI_END,5,9282,9,4,3,1");
                    end
                    obj.Started = false;
                    obj.reply("ACK_STOP");
                case "GET_CAPABILITIES"
                    obj.reply("CAPABILITIES,GUI1,325");
                case "GET_BATCH"
                    if ~obj.Retained, obj.reply("BATCH_EMPTY");
                    else, obj.reply("BATCH_READY,9,2,0,1,1,"+string(double(obj.RetainedAcknowledged))); end
                case "GET_META", assert(t(2)=="9"); obj.reply("META,9,500,1500");
                case "GET_COUNTS", assert(t(2)=="9"); obj.reply("COUNTS,9,1,1,1");
                case "GET_WINDOW", assert(t(2)=="9"); obj.reply("WINDOW,9,0,1000");
                case "GET_CONTEXT", assert(t(2)=="9"); obj.reply("CONTEXT,9,TRIAL,LEVER2,325");
                case "GET_PRESS", assert(t(2)=="9" && t(3)=="1"); obj.reply("PRESS_DATA,9,1,0,201");
                case "ACK_BATCH"
                    assert(t(2)=="9");
                    files = dir(fullfile(obj.OutputRoot,'**','recovered_device_trial_9.mat'));
                    assert(numel(files)==1,'Retained data was ACKed before recovery MAT was finalized.');
                    saved = load(fullfile(files(1).folder,files(1).name));
                    assert(height(saved.pressEvents)==2 && saved.snapshot.Trial==9);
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
                case "SET_VI"
                    obj.reply("ACK_VI,"+join(t(2:end),","));
                case "START"
                    obj.reply("ACK_START"); obj.Started = true;
                    if obj.Mode=="VI"
                        % Recorded from the actual sketch on the host mock:
                        % SET_VI,2000,500,8000,300,0,5 with LEVER2 selected.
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
        function reply(obj,line)
            obj.Rx = [obj.Rx uint8(char(string(line))) uint8(13) uint8(10)];
        end
    end
end
