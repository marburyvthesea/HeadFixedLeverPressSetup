# Lever task GUI

Run `leverTaskGUI` from this branch's folder. The first screen checks the
hardware before any task is selected. It shows both levers and their NO/NC
contacts, provides solenoid priming, and has an independent live-video toggle.
Select a task to show its settings, then press **Start session**.

## Install alongside the working buffered setup

```bash
git fetch origin
git worktree add --track -b test-gui ../LeverPress-gui origin/feature/buffered-task-gui
```

1. Open the new folder's `leverTaskControllerWindow/leverTaskControllerWindow.ino`.
2. Preserve your rig's calibrated `solenoidMs` before uploading. The repository
   retains 325 ms; your more recent working setup used 300 ms. Use the actual
   calibrated value from your working local sketch. The GUI displays its readback.
3. Upload that single sketch to the UNO R4 WiFi. It supports the GUI and all
   four standalone tasks. Existing working checkouts remain available.
4. Set MATLAB's Current Folder to `LeverPress-gui`, close Serial Monitor, and run:

   ```matlab
   leverTaskGUI
   ```

MATLAB must support `uifigure`, `uigridlayout`, `serialport` and `timer`.
Image Acquisition Toolbox and the appropriate camera adaptor are needed when
video is selected. Leave both video options off for a camera-free session.

## Hardware checks

Enter the COM port or use **Find ports**, then **Connect**. The GUI first sends
STOP and checks the firmware's GUI capability reply. Old firmware cannot
enable GUI priming merely because it acknowledges STOP.

- The two lever labels show PRESSED, RELEASED or INVALID, plus contact states.
  INVALID means the NO/NC pair is both open or both closed; a brief transition
  can also appear while the switch changes. These checks do not count rewards.
- **Print lever states** reports changes and periodic state lines in the status
  log and MATLAB Command Window while the task is stopped.
- **Prime solenoid ON** holds the valve open until switched off. It is manual
  priming rather than a counted task reward. A renewed 2-second lease closes
  priming if GUI keepalives stop. The GUI requires a new ON action after a
  missed lease. STOP/disconnect/close also request priming OFF.
- This watchdog requires the firmware loop and UART driver to continue running;
  it is not a separate hardware cutoff.
- **Show live video** and **Record session video** are independent selections.
  The setup screen embeds the live view. During a session the runner owns the
  camera and uses the normal MATLAB preview window when display is selected.

Diagnostic polling and its serial port are closed before a task runner opens
the port. Hardware controls are disabled during tasks. **Stop session** and
closing the window request STOP through the active runner, which finishes
readout/saving and releases its resources. They do not open a second serial
connection or send competing commands from a timer.

## Tasks and individual press times

| Selection | Standalone script | Behavior and press capture |
| --- | --- | --- |
| Immediate reward | `deliverWaterImmediatelyAfterEveryPress_selectLevers_unified.m` | A selected-lever press earns a pulse. Both levers' session detections retain their Arduino timestamps. |
| Buzzer/full trial | `runBuzzerLeverSessionVideoRecord_unified.m` | A selected press during the trial qualifies for one end-of-trial reward. Both levers' in-trial times are buffered. |
| Random active window | `runRandomActiveWindowLeverSession.m` | A selected press inside the randomized window qualifies. Both levers' early/window/late press times are buffered. |
| Omission | `runOmissionLeverSessionVideoRecord.m` | Withhold for the full interval to earn water. A selected press cancels that attempt, waits the reset delay, then starts a new cued interval. Both levers' in-interval times are recorded. |
| Random interval, trial-start buzzer | `runRandomIntervalLeverSession.m` | Buzzer starts each trial; the reward arms silently after an exponential delay; the next selected press opens the valve at once and ends the trial. In-trial press times of both levers are buffered. See below. |
| Variable interval | `runVariableIntervalLeverSession.m` | Free-running schedule of Manusky et al. 2026: once per interval a reward arms at a random time and the next selected press earns tone + reward. Every press of both levers is timestamped. See below. |

The omission contingency matches the existing reset-on-press standalone task.
Its selected presses are marked `SelectedLever`; `Qualifying` is false because
they do not earn a reward. Immediate events use `Trial=0`, with no trial-relative
time. Their session time origin is the first detected press. Omission session
time starts at the first cued interval. All raw event times are Arduino millis
values at debounced detection; host receipt/readout times are labeled separately.

The full-trial and random-window modes keep the existing BATCH protocol:
1,024 records per trial, no serial output during timed trials/reward pulses,
and a finalized MAT checkpoint before ACK and CONTINUE. Intertrial presses
are not timestamped in those modes. Immediate/omission use their live event
protocols; the BATCH silence guarantee does not apply to those two modes.

Settings include session time, lever selection, reward cap, output identifiers,
camera settings, and the fields appropriate to the chosen task. Window onset
and duration each have minimum/maximum inputs. Fixed duration uses equal bounds.
The latest onset plus longest duration must fit inside the total trial.
`Inf` disables a host count cap. Immediate caps can include already-queued
records while stopping; they are not a hardware-exact maximum pulse count.

## Random interval with a trial-start buzzer (RI) task

This is the RI design of `leverTaskControllerRI.ino` and the earlier
standalone `runRandomIntervalLeverSession.m`, moved into the unified sketch and
the trial-buffered runner so that it can be selected in the GUI. The standalone
script of the same name now calls the shared runner.

- The buzzer sounds at trial onset, as in the full-trial and window tasks.
- The arming latency is drawn from an exponential distribution with mean
  `riMeanIntervalSeconds`, truncated at `trialSeconds` (the trial cap).
- Arming is silent: no tone, no output pin and no serial message mark it.
- The first fresh selected-lever press at or after arming opens the valve
  immediately and ends the trial. Earlier presses have no consequence and do
  not reset the timer. Once armed, the reward stays available until the cap.
- A trial that reaches the cap ends without reward. The pause then runs, the
  data is read out and saved, and the next buzzer starts a fresh draw.

Inside a trial the arming hazard is constant at 1/mean. Truncation at the cap
is the only departure: a fraction exp(-cap/mean) of trials reach the cap before
arming (1.8% at 4x the mean, 0.03% at 8x). The runner prints that fraction and
warns when the cap is under 4x the mean. Defaults: mean 30 s, cap 120 s, pause
1 s, buzzer 0.5 s at 4 kHz.

Transport is the BATCH protocol of the window task: no USB output during the
trial or the reward pulse, a MAT checkpoint before the board is acknowledged,
and CONTINUE before the next trial. Presses between trials are not timestamped.
The buffer holds 1,024 presses per trial; a trial that exceeds it is aborted
without reward and the session stops, so keep the cap within a range the
animal cannot fill.

Saved data: the standard trial columns, with `WindowStartMs` holding the arming
latency and `WindowEndMs` the cap, plus `ArmOffsetMs`, `ScheduleArmed` (false
when the draw exceeded the cap), `HarvestOffsetMs`, `CollectionLatencyMs`
(arming to rewarded press; NaN without a reward) and the pre/post-arming press
counts per lever. `pressEvents.Phase` is PREARM or ARMED and `Qualifying` marks
the harvesting press. A rewarded trial ends at its harvesting press, so
`ArduinoEndMs` is the press time and the valve-open time.

Controller commands: `SET_TASK,RI`, `SET_TRIAL,<capMs>,<pauseMs>,<buzzerMs>,<Hz>`,
then `SET_RI,<meanIntervalMs>,<seed>`. With logging OFF the sketch still emits
the `RI_START` / `RI_END` / `RI_ABORT` records of the earlier RI sketch.

## Variable interval (VI) task

This task reproduces the variable-interval training of Manusky et al. 2026,
"Goal-directed actions and habits in head-fixed mice" (Front. Behav. Neurosci.
20:1751553, doi:10.3389/fnbeh.2026.1751553). The paper names the schedules
VI15s and VI30s and ran them with the Otis-lab REACHER firmware. Its
`operant_VI` sketch (2025 releases) and the current `vi` sketch use the same
rule, which this task implements:

- Cycles of the interval length T run back to back from START to STOP. There
  are no trials, no trial-onset buzzer, no pauses and no CONTINUE handshake.
- In each cycle the reward arms at a uniformly random millisecond in [0, T)
  and stays armed until the cycle ends.
- The first selected-lever press while it is armed starts the tone at once and
  opens the valve after the press-to-reward delay. At most one reward per
  cycle. A reward that is not collected is lost when its cycle ends.
- Every other press, and every press of the unselected lever, has no
  consequence. All of them are timestamped and classified.

This is not a Fleshler-Hoffman VI and not a constant-probability random
interval schedule: the time from one armed reward to the next ranges from 0 to
2T with mean T, and the armed reward is held only until the cycle boundary.

| Setting | Default | Source |
| --- | --- | --- |
| Interval T | 30 s (15 s for the single VI15 day) | Paper |
| Session | 60 min | Paper |
| Tone at the rewarded press | 1 s, 8 kHz | Paper |
| Press-to-reward delay | 1 s (valve opens at tone offset) | Paper: tone "followed by" reward; REACHER 2025 started the pump at cue offset |
| Post-reward timeout | 0 s (off) | The 2025 `operant_VI` sketch applied none. Later REACHER releases default to 20 s; set 20 to match those. |
| Reward | One valve pulse of the sketch's `solenoidMs` | Rig. The paper delivered 12.5 uL of 10% Ensure over 2 s. |
| Random seed | New seed per session, saved | Rig addition; REACHER seeds from pin noise. |

Paper sequence: FR1 until 50 active presses per 60-min session on two
consecutive days, VI15 for 1 day, then VI30 for 2 days (limited training) or
7 days (overtraining). The paper's FR1 stage paired every active press with
the tone; the Immediate task here has no tone.

Controller lines (live, as in Immediate/Omission):

```text
VI_CYCLE,<cycle>,<cycleStartMs>,<availableOffsetMs>
VI_PRESS,<pressNumber>,<leverId>,<REWARD|EARLY|LATE|TIMEOUT|UNSELECTED>,<cycle>,<pressMs>
VI_REWARD,<rewardNumber>,<pressNumber>,<cycle>,<pressMs>,<valveOpenMs>
VI_REWARD_CANCELLED,<pressNumber>,<cycle>,<pressMs>      (STOP before the valve opened)
VI_END,<cycle>,<stopMs>,<presses>,<earned>,<valveOpens>,<cancelled>
```

Saved data: `results` has one row per cycle (`Outcome` EARNED or MISSED;
`WaterDelivered` is 1 when that cycle's earned reward reached the valve;
the cycle cut short by STOP has `Completed` false). `pressEvents` has one row
per press with `Phase` set to the class above, `Trial` set to the cycle and
`Qualifying` true for the rewarded press. The MAT file and
`_vi_cycles.csv` / `_vi_rewards.csv` add `viSchedule` (cycle onsets and
availability times) and `viRewards` (rewarded press and valve-opening times).
The runner cross-checks every record against the schedule and the
controller's `VI_END` totals. Session time zero is the onset of cycle 1.

A sketch without this task answers `ERROR,INVALID_TASK`; the runner then asks
for the updated sketch to be uploaded. The four existing tasks are unchanged.

## Data and standalone use

Each session creates a timestamped output folder containing MAT data, CSV tables,
`serial.log`, and optional AVI video. The final output path appears in the GUI.
The most recent results are also in the returned figure's `UserData`.
Callback handles and GUI objects are removed before settings are saved.

Full-trial/window sessions save `_batch.mat`; immediate/omission save `_live.mat`.
Both include `results`, `pressEvents`, `pressEventInfo`, `settings` and `session`.
Immediate result rows describe presses; omission result rows describe interval
attempts. Omission abort end times are NaN because that legacy summary has no
Arduino end timestamp. Its rewarded interval end is reconstructed from onset
plus the configured deadline; individual press times are directly reported.

Unacknowledged BATCH data is recovered and saved before any runner switches
tasks. Diagnostic controls never acknowledge or erase those records. A reset
or power loss still destroys volatile board RAM. Recovered snapshots cannot
identify their prior subject/session and are marked with that limitation.

The existing click-through scripts remain usable without the GUI. Immediate
and omission now call the same settings-based runner as the dropdown. Custom
calls can use:

```matlab
settings = leverTaskDefaults("WINDOW");
settings.portName = "COM4";
settings.videoFolder = "D:\Data\LeverPress";
settings.sessionMinutes = 40;
[results,pressEvents,session] = runLeverTaskSession(settings);
```

## Verification

The host C++ checks pass for hardware reports, priming/expiry/STOP/interlock,
omission timing events, and unchanged buffered trial/reward/data-retention
behavior. MATLAB integration tests use temporary serial factories that reject
physical ports and exercise actual runners, checkpoint-before-ACK, callbacks,
task cancellation, live timing and recovery:

```matlab
addpath('tests');
test_buffered_decoder
test_buffered_runner
test_live_runner
```

The VI task has its own host check, which runs the actual sketch through
one-hour simulated sessions and compares every press with the REACHER rule:

```sh
g++ -std=c++17 -O1 -Wall -Wextra -Werror -I tests tests/vi_controller_test.cpp -o /tmp/vi_controller_test
/tmp/vi_controller_test
```

`test_live_runner` now also replays a VI transcript recorded from the sketch.

The RI task has the same kind of host check (silent arming, immediate harvest,
cap, exponential arming latency, BATCH silence and readout), and
`test_buffered_decoder` / `test_buffered_runner` now include RI cases:

```sh
g++ -std=c++17 -O1 -Wall -Wextra -Werror -I tests tests/ri_controller_test.cpp -o /tmp/ri_controller_test
/tmp/ri_controller_test
```

MATLAB/UI, camera and physical board execution are unavailable in the authoring
environment. Those MATLAB tests have not been executed here. Test lever
readback and priming OFF, then a short session of each mode on the rig before
using the GUI for data collection.
