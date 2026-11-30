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

MATLAB/UI, camera and physical board execution are unavailable in the authoring
environment. Those MATLAB tests have not been executed here. Test lever
readback and priming OFF, then a short session of each mode on the rig before
using the GUI for data collection.
