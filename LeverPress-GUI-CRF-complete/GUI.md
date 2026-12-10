# Lever task GUI

Run `leverTaskGUI` from this branch's folder. The first screen checks the
hardware before any task is selected. It shows both levers and their NO/NC
contacts, provides solenoid priming, and has an independent live-video toggle.
Select a task to show its settings, then press **Start session**.

**Globus transfers...** below the video display optionally launches your
existing transfer scripts through SSH to the Mac, or through a configured
local Bash. It supports either script, the ordered pair, and opt-in execution
after a successful saved session. See [GLOBUS_TRANSFERS.md](GLOBUS_TRANSFERS.md)
for SSH setup, source-PC/NetID roles, logs and completion semantics.

## Install alongside the working buffered setup

Extract the complete update into a new folder. Keep all MATLAB helpers together.
This update requires one firmware upload to add cued continuous reinforcement
while retaining RI/VI and the latest omission limits on the Arduino. See
[CRF_PROTOCOL.md](CRF_PROTOCOL.md) and [RI_COMPATIBILITY.md](RI_COMPATIBILITY.md).

1. Open the new folder's `leverTaskControllerWindow/leverTaskControllerWindow.ino`.
2. The included sketch preserves the latest supplied calibration of 250 ms.
   Check `solenoidMs` against your rig's current calibrated value before uploading.
   The GUI displays its readback.
3. Upload that single sketch to the UNO R4 WiFi. It supports the GUI and all
   seven standalone tasks. Switching tasks requires no further upload. Existing
   working checkouts remain available.
4. Set MATLAB's Current Folder to the new folder, close Serial Monitor, and run:

   ```matlab
   leverTaskGUI
   ```

MATLAB must support `uifigure`, `uigridlayout`, `serialport` and `timer`.
Image Acquisition Toolbox and the appropriate camera adaptor are needed when
video is selected. Leave both video options off for a camera-free session.

The complete MATLAB download contains every runtime helper. Extract it into a
new folder and set MATLAB's Current Folder to the folder containing
`leverTaskGUI.m`. Startup and Start check for missing files and conflicting
copies elsewhere on the MATLAB path. A missing `runLeverTaskSession.m` is an
incomplete MATLAB installation and requires no Arduino reflash.

The exact USB-bridge log `E (...) TUSB:BCD: Unknown Condition` is recorded and
excluded from protocol replies. Other diagnostics, Arduino ERROR/READY records,
malformed lines and timeouts retain their normal error handling. This change
does not establish the cause of the USB bridge's diagnostic condition.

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
| Omission | `runOmissionLeverSessionVideoRecord.m` | Each selected press restarts withholding; completing the press-free interval earns water. Stop at the earned reward limit or final time limit. Both levers' in-interval times are recorded. |
| Random interval (RI) | `runRandomIntervalLeverSession.m` | A trial-start buzzer precedes silent exponential arming. The first fresh selected press after arming opens water immediately and ends the trial. Both levers' in-trial times are buffered. |
| Variable interval (VI) | `runVariableIntervalLeverSession.m` | Free-running fixed cycles have uniform availability offsets. The first selected press after availability starts a tone and configurable reward delay. Both levers' session detections are recorded. |
| Continuous reinforcement + buzzer (CRF) | `runCuedContinuousReinforcementSession.m` | Each buzzer immediately arms the selected lever. Its first fresh press earns immediate water. The next cue follows the pulse and adjustable pause. Both levers' armed-period detections are buffered. |

### Continuous reinforcement with a buzzer

Choose **Continuous reinforcement + buzzer**. Set the active lever, **Pause after
reward pulse**, buzzer duration/frequency and reward/session limits. Defaults are
100 rewards, a 40-minute session limit, a 1-second pause, and a 0.5-second 4 kHz
tone. The default output folder is `D:\Data\JJM\HeadFixedLeverPress`.

Each buzzer marks immediate availability: there is no random arming wait or
trial deadline. The first fresh press of the selected lever opens water
immediately, including if the tone is still playing, and ends that opportunity.
An inactive-lever press is recorded while armed but earns no water. A held lever
must be released and freshly pressed; it does not automatically collect again.

The configurable pause starts **after the valve pulse closes**. With the current
250 ms pulse and a 1-second pause, the next cue/availability starts no sooner
than 1.25 seconds after the rewarded press. Saving/readout can extend this
minimum before MATLAB sends CONTINUE. Presses during the pulse and pause are
ignored and are not timestamped. When armed, both levers' detection times are
buffered silently, saved to a finalized MAT checkpoint, then acknowledged.

The session ends at its reward limit, time limit, or user Stop. A waiting
opportunity can be stopped even if the animal never presses; there is no
artificial trial timeout. CRF is separate from RI, omission and the existing
immediate mode. Use the same unified firmware when selecting any of them.

### Random interval with a trial-start buzzer

Choose **Random interval: buzzer then arm**. Set **Mean arming wait**, **Maximum
trial duration**, the buzzer, active lever, pause, reward/session limits and seed.
Defaults are a 15-second mean and 90-second trial cap. A blank seed selects and
saves a new seed; an integer repeats the sequence of draws.

The trial starts with one buzzer and an exponential arming wait. This gives a
constant conditional arming probability before the cap. Arming is silent:
there is no additional tone or other cue when availability begins. Earlier
presses and inactive-lever presses never reset the wait. The first fresh
active-lever press after arming and before the cap opens water immediately and
ends the trial. A held lever must be released and pressed again. Availability
persists until collection or the trial cap; there is no shorter active window.

A draw reaching or exceeding the cap never arms. It is not redrawn from a
bounded distribution, and the cap does not force arming. A cap four times the
mean leaves about 1.8% of trials scheduled never to arm. Changing that ratio
changes this fraction, not the constant hazard before the cap. A trial can also
be unrewarded if it arms but no active press collects before the cap.

RI uses the existing silent BATCH transport and durable MAT checkpoints.
`pressEvents` distinguishes `PREARM` and `ARMED` detections, with selected-lever
and qualifying flags. Results retain `ArmOffsetMs`, `ArmScheduledWithinTrial`,
`ScheduleArmed`, `HarvestOffsetMs`, `CollectionLatencyMs` and pre/post-arming
counts. `ScheduleArmed` reports whether the captured trial actually reached
its scheduled arming time; an aborted trial may have a valid planned arm time
without reaching it. Collection latency is arm-to-reinforced-press time and
is NaN without reward. Intertrial presses are not timestamped in BATCH modes.

### Separate variable-interval cycles

**Variable interval: free-running cycles** retains the remote branch's separate
VI mode. It has no trial-start buzzer and no CONTINUE-driven trial boundaries.
Each cycle draws a uniform availability offset; availability expires at the
cycle end. An earned press starts the tone, then water follows the configured
delay. Defaults are 30-second cycles, a 1-second 8 kHz tone and 1-second reward
delay. VI has its own initially 60-minute session-length setting; changing to
VI and back does not replace other tasks' chosen session/final-time limit.

This VI mode differs from RI and from the **VI60/VI80** random-window presets,
whose names describe the lab's percentage of active trial time.

### Omission limits

Omission defaults to a **15-second press-free interval**, **100 earned rewards**,
and a **40-minute final time limit**. All three inputs are editable in the GUI.
The first limit reached ends the session. Presses restart the withholding clock
but never reset the total elapsed time or count toward the reward limit.
**Pause after a press** defaults to 0 for an immediate restart; a positive value
adds that delay before the next withholding interval. Unselected-lever presses
are recorded but do not reset withholding. A held lever produces one debounced
press, rather than repeated presses.

With no selected presses, 100 rewards require 100 successful 15-second intervals.
The session lasts longer than 25 minutes because valve pulses and the configured
post-reward pauses also take time. Priming does not count toward the reward limit.
Set the final time limit high enough for the desired training duration; a time
cutoff can end a session with fewer than 100 rewards.

The unified controller enforces omission reward and elapsed-time limits as well
as MATLAB. The final reward pulse completes before STOP is acknowledged. These
loop-based checks require the controller to keep running; they are not an
independent hardware timer. The GUI configures them before START using
`SET_OMISSION_LIMITS,<rewardCount>,<sessionDurationMs>`; zero disables an individual
firmware limit. Legacy tasks that do not send this command retain their behavior.
The final duration is rounded to milliseconds and must be between 1 and
2,147,483,647 ms. Saved `session.DeviceOmissionLimitsConfigured` confirms the
board acknowledged both limits; `session.DeviceStopReason` records a reported
device limit stop, while `session.StopReason` also includes MATLAB/user stops.

Omission selected presses are marked `SelectedLever`; `Qualifying` is false because
they do not earn a reward. Immediate events use `Trial=0`, with no trial-relative
time. Their session time origin is the first detected press. Omission session
time starts at the first cued interval. All raw event times are Arduino millis
values at debounced detection; host receipt/readout times are labeled separately.

The full-trial, random-window, random-interval and CRF modes keep the BATCH protocol:
1,024 records per trial, no serial output during timed trials/reward pulses,
and a finalized MAT checkpoint before ACK and CONTINUE. Intertrial presses
are not timestamped in those modes. Immediate/omission use their live event
protocols, as does VI; the BATCH silence guarantee does not apply to live modes.

Settings include session time, lever selection, reward cap, output identifiers,
camera settings, and the fields appropriate to the chosen task. Window onset
and duration each have minimum/maximum inputs. Fixed duration uses equal bounds.
The latest onset plus longest duration must fit inside the total trial.
`Inf` disables a count cap. Immediate caps can include already-queued
records while stopping; they are not a hardware-exact maximum pulse count.

### Active levers and window presets

The **Active lever(s)** dropdown is present for every task: **LEVER1**, **LEVER2**
or **BOTH**. It configures the Arduino's selected-lever rule and is saved with
the session settings. Window presets do not change the selected lever, mouse ID
or output filename.

For **Random active window**, select a **Window schedule**:

| Schedule | Total trial | Random onset range | Active duration | Active fraction |
| --- | --- | --- | --- | --- |
| VI60 | 15 s | 0-6 s | 9 s | 60% |
| VI80 | 15 s | 0-3 s | 12 s | 80% |
| VI60 | 30 s | 0-12 s | 18 s | 60% |
| VI80 | 30 s | 0-6 s | 24 s | 80% |

These names follow the lab's active-time convention. A named preset uses the
chosen total trial duration, keeps active duration fixed within each trial,
and places its onset uniformly in the available interval. Changing total trial
duration recalculates the named preset. Editing any onset or duration bound
selects **Custom** and retains the edited values.

The form reports the resolved active seconds, percentage and onset range. For
variable Custom durations it shows the minimum/maximum percentages. Values
resolve to integer milliseconds; very short trials can therefore differ from
the named percentage. Invalid bounds disable Start until they fit.

Session duration, reward cap, intertrial pause, buzzer duration/frequency, random
seed, identifiers and output folder are entered in the same form. Session
handshake/reply timeouts and the buffered serial stall grace are also editable.
The setup-screen connection uses its normal diagnostic timeouts. The baud rate
remains 115200 and MAT checkpoint saving remains enabled for buffered data.

MAT files retain the resolved `settings.activeLevers`, `settings.windowPreset`,
timing ranges and `sessionWindowPreset`, plus each trial's actual drawn window.
Explicit ranges passed from a standalone script remain authoritative. A stale
preset label is normalized to Custom when those resolved ranges do not match.

### Optional mouse-to-lever CSV

Check **Use CSV**, browse to your assignments file, select a task and enter the
**Mouse ID**. Commit the field with Enter or by clicking another field. A match
fills **Active lever(s)** for any task. The feature is off by default.

```csv
MouseID,ActiveLever
m7287,LEVER1
m7288,LEVER2
m7289,BOTH
```

`examples/mouse_levers.csv` is an editable format example. Header aliases
`mouse_id`/`Mouse` and `active_levers`/`Lever` also work. Lever values may be
LEVER1, LEVER2, BOTH, 1 or 2, ignoring case. IDs are imported as text, preserving
leading zeros. Matching uses the full ID, ignoring case and surrounding spaces.
Enter the mouse ID alone; use Output file base for labels such as VI60/VI80.

The status line shows matches, missing IDs and file errors. Missing IDs and
invalid/conflicting assignments leave the current lever selection unchanged.
Conflicting duplicate mouse rows and ambiguous headers are rejected. Identical
duplicate assignments use their first data row. The source CSV is never edited.

Manual lever overrides remain available. They persist across task changes and
Start for the same mouse ID. Changing the mouse ID, changing/enabling the CSV,
or pressing **Lookup now** performs a fresh lookup. Use Lookup now after editing
the CSV externally or to reapply its assignment after a manual override.
Turning lookup off keeps the current lever selection. CSV controls are disabled
during acquisition and never send Arduino commands.

`settings.mouseLeverLookup` records whether lookup was enabled, the source file,
matched mouse and data-row index, suggested lever, lookup/modification times,
manual/CSV selection source, and final selected lever. The same settings are
retained in `session.Settings`. Actual session configuration still uses the
visible Active lever(s) value and the Arduino's matching acknowledgment.

## Data and standalone use

Each session creates a timestamped output folder containing MAT data, CSV tables,
`serial.log`, and optional AVI video. The final output path appears in the GUI.
The most recent results are also in the returned figure's `UserData`.
Callback handles and GUI objects are removed before settings are saved.

Full-trial/window/RI/CRF sessions save `_batch.mat`; immediate/omission/VI save `_live.mat`.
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

The host C++ suite checks hardware reports, priming/expiry/STOP/interlock,
omission timing and reward/time limits, and buffered trial/reward/data-retention
behavior. MATLAB integration tests use temporary serial factories that reject
physical ports and exercise actual runners, checkpoint-before-ACK, callbacks,
task cancellation, live timing and recovery:

```matlab
addpath('tests');
test_buffered_decoder
test_buffered_runner
test_live_runner
test_window_presets
test_gui_window_presets
test_gui_interval_modes
test_gui_crf_mode
test_mouse_lever_lookup
test_gui_mouse_lookup
test_bridge_diagnostics
```

MATLAB/UI, camera and physical board execution are unavailable in the authoring
environment. Those MATLAB tests have not been executed here. Test lever
readback and priming OFF, then a short session of each mode on the rig before
using the GUI for data collection.
