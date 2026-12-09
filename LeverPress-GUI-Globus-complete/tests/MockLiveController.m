classdef MockLiveController < handle
    % Explicitly fake serial endpoint; the test factory refuses physical ports.
    properties
        Rx = uint8([])
        Mode = "IMMEDIATE"
        OmissionMs = 1000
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
                    obj.Mode = t(2); obj.reply("ACK_TASK,"+obj.Mode);
                case "SET_ACTIVE", obj.reply("ACK_ACTIVE,"+t(2));
                case "SET_PRESS_LOG", obj.reply("ACK_PRESS_LOG,"+t(2));
                case "SET_OMISSION"
                    obj.OmissionMs = str2double(t(2)); obj.reply("ACK_OMISSION,"+join(t(2:end),","));
                case "START"
                    obj.reply("E (254792) TUSB:BCD: Unknown Condition");
                    obj.reply("ACK_START");
                    if obj.Mode=="IMMEDIATE"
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
