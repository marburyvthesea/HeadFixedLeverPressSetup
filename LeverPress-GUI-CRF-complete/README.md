# Lever tasks with hardware checks and a MATLAB GUI

This feature adds a task dropdown and hardware checks to the working buffered
lever controller. Run `leverTaskGUI` after uploading this branch's unified
`leverTaskControllerWindow/leverTaskControllerWindow.ino`.

The initial screen shows both lever states and NO/NC contacts, optional state
printing, a solenoid priming toggle, and a live-video toggle. Select immediate
reward, full-trial response, random active window, omission, random interval
(RI), free-running variable interval (VI), or continuous reinforcement with a
buzzer (CRF) to show its inputs.
The GUI and click-through scripts use the same session functions and one sketch.

See [GUI.md](GUI.md) for installation in a separate worktree, calibration,
controls, saved press timestamps, recovery and testing. The working
`experiment/buffered-trial-logging` branch is kept intact.

Full-trial, random-window, RI and CRF sessions retain buffered press timing and saving
before acknowledgment. Immediate and omission sessions save individual Arduino
press timestamps through their event protocols. Omission defaults to 15 seconds
of withholding per reward, stopping at 100 earned rewards or a configurable
40-minute final cutoff. Each selected press restarts withholding; presses and
reset attempts do not count as rewards. Pulse time and reward pauses add to
the minimum session duration. [BATCH_LOGGING.md](BATCH_LOGGING.md) describes the
buffered protocol in detail.

RI sounds one trial-start buzzer, then silently arms after an exponential wait.
Only the first fresh selected-lever press after arming and before the trial cap
earns immediate water. Early/inactive presses never reset the wait. See
[RI_COMPATIBILITY.md](RI_COMPATIBILITY.md) for the schedule and merged source.

CRF sounds a buzzer at each re-arming. The selected lever is immediately
available, and its first fresh press earns immediate water. The adjustable pause
starts after the reward pulse closes; saving/readout can extend that minimum.
There is no random wait or trial deadline. Both levers' armed-period timestamps
are saved; pulse/pause presses are ignored. See [CRF_PROTOCOL.md](CRF_PROTOCOL.md).

This update requires uploading the included unified sketch once for CRF and
the retained RI/VI and omission reward/time limits. That sketch runs every task; no
upload is needed when switching task types. Keep your local COM/camera/output
settings and calibrated valve pulse. The included sketch uses the latest
supplied calibration of 250 ms; verify your rig's actual value before uploading.
Manual priming is separate from counted session water deliveries.

Host firmware tests are included. MATLAB integration tests remain
unexecuted here because MATLAB and the physical rig/camera are unavailable.

## Optional Globus script launcher

Open **Globus transfers...** in the GUI to run either existing transfer script
or both in order through SSH to the Mac. The Windows source collection remains
the data source. Optional post-session execution waits for the runner to finish
saving and confirming STOP. See [GLOBUS_TRANSFERS.md](GLOBUS_TRANSFERS.md) for
configuration and the distinction between script exit and cloud task completion.
