# Lever tasks with hardware checks and a MATLAB GUI

This feature adds a task dropdown and hardware checks to the working buffered
lever controller. Run `leverTaskGUI` after uploading this branch's unified
`leverTaskControllerWindow/leverTaskControllerWindow.ino`.

The initial screen shows both lever states and NO/NC contacts, optional state
printing, a solenoid priming toggle, and a live-video toggle. Select immediate
reward, full-trial response, random active window, or omission to show its inputs.
The GUI and click-through scripts use the same session functions and one sketch.

See [GUI.md](GUI.md) for installation in a separate worktree, calibration,
controls, saved press timestamps, recovery and testing. The working
`experiment/buffered-trial-logging` branch is kept intact.

Full-trial and random-window sessions retain buffered press timing and saving
before acknowledgment. Immediate and omission sessions save individual Arduino
press timestamps through their event protocols. The original omission reset
contingency is preserved. [BATCH_LOGGING.md](BATCH_LOGGING.md) describes the
buffered protocol in detail.

Keep your local COM/camera/output settings and calibrated valve pulse. The
repository sketch retains 325 ms; use your rig's actual calibrated value before
uploading. Manual priming is separate from counted session water deliveries.

Host firmware tests pass. MATLAB integration tests are included but remain
unexecuted here because MATLAB and the physical rig/camera are unavailable.

## Optional Globus script launcher

Open **Globus transfers...** in the GUI to run either existing transfer script
or both in order through SSH to the Mac. The Windows source collection remains
the data source. Optional post-session execution waits for the runner to finish
saving and confirming STOP. See [GLOBUS_TRANSFERS.md](GLOBUS_TRANSFERS.md) for
configuration and the distinction between script exit and cloud task completion.
