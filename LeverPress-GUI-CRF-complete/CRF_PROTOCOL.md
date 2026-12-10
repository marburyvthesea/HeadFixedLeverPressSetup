# Cued continuous reinforcement

The GUI's **Continuous reinforcement + buzzer** option and
`runCuedContinuousReinforcementSession.m` use task mode `CRF` in the same unified
Arduino sketch as IMMEDIATE, TRIAL, WINDOW, OMISSION, RI and VI.

## Contingency and controls

1. Sound the configured buzzer and immediately arm the selected lever(s).
2. Wait without a trial deadline. The first fresh active-lever press commands
   water immediately and ends availability. The press need not wait for tone
   offset. Inactive-lever presses during availability are timestamped without
   earning water or changing the schedule.
3. Finish the valve pulse, then wait the configured minimum pause. MATLAB reads,
   validates and saves the captured data before ACK/CONTINUE permits another
   opportunity. If readout/saving outlasts the pause, re-arming waits for it.
4. Sound the next buzzer and immediately arm again.

Collecting a reward does not truncate CRF's programmed tone: it can continue
through the water pulse or pause. STOP silences it, and a new cue replaces an
older tone if the configured tone is longer than the complete cycle.

Default inputs are 100 rewards, 40 minutes, a 1-second pause, and a 0.5-second
4 kHz tone. **LEVER1 / LEVER2 / BOTH** remains manually selectable; optional CSV
lookup and manual overrides apply as in other tasks. The output default remains
`D:\Data\JJM\HeadFixedLeverPress`. Buzzer duration/frequency, pause and reward/time
limits are adjustable. `Inf` disables the reward cap.

Pause time is measured from valve closure. With the current 250 ms pulse, a
1-second pause gives at least 1.25 seconds from a rewarded press to the next cue.
A lever held through re-arming must be released and freshly pressed; held state
does not cause repeated rewards. Presses during the pulse and pause are ignored
and are not timestamped. Stop and the session time limit can end an opportunity
that is still waiting for a press.

## Shared firmware and saved data

Upload the included `leverTaskControllerWindow/leverTaskControllerWindow.ino`
once for this update. It retains the 250 ms calibration and all other task modes;
no firmware change is needed when switching tasks.

Configuration while stopped is `SET_TASK,CRF`, followed by
`SET_CRF,<pauseMs>,<buzzerMs>,<frequencyHz>` with exact ACK echo. CRF requires its
configuration before START. BATCH logging is selected by the shared runner.
`GET_CONTEXT` reports CRF; `GET_WINDOW` returns `0,0` to identify the absence of
a finite response window. Metadata end time is the rewarded press or abort.

Both levers' armed-period detections are retained silently in the board's
1,024-event buffer. There is no USB output during availability or its reward
pulse. The runner reads the immutable snapshot, validates counts, finalizes a
MAT checkpoint, then acknowledges it. A full buffer aborts with an explicit
dropped-event count rather than silently overwriting timestamps. Unacknowledged
RAM can be recovered on reconnect if the board has not reset or lost power.

Each `_batch.mat` contains `results`, `pressEvents`, raw `trialBatches`, per-trial
checks, settings and session metadata. CSV tables are exported by the shared
runner. Arduino detection times and trial/session-relative times retain their
meaning; host receipt time is readout time. Reward counts describe valve
commands, not measured water flow.

CRF is its own task choice. It does not change omission's active-press reset
rule, RI's silent random arming, WINDOW's active fractions, or full-trial
end-of-trial rewards. Existing video, priming, CSV, Globus and dependency checks
remain available. MATLAB/UI and physical-rig execution must be verified on the
rig; included MATLAB tests have not been run in this environment.
