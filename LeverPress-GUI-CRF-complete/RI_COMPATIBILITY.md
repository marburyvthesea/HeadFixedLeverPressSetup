# Random interval in the complete GUI

This update merges RI/VI from `feature/buffered-task-gui`, pinned at
`1c9bac55b6d6bf408ca895073a578183f331d2ee`, into the complete omission-limit GUI.
The remote version alone did not contain the latest omission-limit commands,
CSV lookup, active-window presets and Globus launcher controls. Use the complete
set of helpers in this folder rather than replacing only the `.ino` or GUI.

The complete bundle now also includes CRF; see [CRF_PROTOCOL.md](CRF_PROTOCOL.md).
One `leverTaskControllerWindow/leverTaskControllerWindow.ino` supports all seven
task modes. It retains the latest supplied 250 ms valve pulse. Upload it once;
switching modes requires no reflash. Manual **LEVER1 / LEVER2 / BOTH** selection
and optional mouse-to-lever CSV lookup are available in every mode.

| Mode | Cue and reward rule | Saved press timing |
| --- | --- | --- |
| IMMEDIATE | Selected press earns a valve pulse | Both levers' session detections, live |
| TRIAL | Trial-start buzzer; selected press qualifies for water at trial end | Both levers during the trial, BATCH |
| WINDOW | Trial-start buzzer; selected press inside the random active window qualifies for water at trial end | Both levers during the trial, BATCH |
| OMISSION | Withhold for 15 s; a selected press restarts withholding | Both levers during intervals, live |
| RI | Trial-start buzzer; silent exponential arming; first fresh selected press collects immediate water | Both levers during the trial, BATCH |
| VI | Free-running uniform-availability cycles; an earned press starts tone and reward delay | Both levers' session detections, live |
| CRF | Each buzzer starts immediate availability; a fresh selected press collects immediate water, then pulse/pause precede the next cue | Both levers while armed, BATCH |

## RI timing rule

Each buzzer starts one trial and one exponential arming wait. **Arming has no
additional cue**. The hazard is constant: while unarmed and before the trial
cap, the probability of arming over the next short interval does not increase
with time already waited. The exponential describes waiting-time density, not
an increasing hazard. In continuous time, the probability of arming in the next
`dt` seconds is `1 - exp(-dt / meanSeconds)`.

A wait at or beyond the cap never arms. Such a wait is not resampled from a
bounded distribution, and arming is never forced at the cap. With mean 30 s
and cap 120 s, `exp(-120/30)`, about 1.8%, are scheduled never to arm. The
conditional hazard stays flat before the cap for other cap/mean ratios too.

Before arming, presses are recorded but have no scheduled consequence. They
never restart arming. After arming, availability persists to collection or the
cap. Only the first fresh press on the selected lever(s) can collect. A held
lever must be released and pressed again. Collection opens the valve immediately
and ends the trial, with no post-press reward delay or arming cue. Unselected
presses never earn water or change the schedule. A trial reaching the cap
without collection ends without water. The next buzzer follows the configured
pause and MATLAB's saved-data acknowledgment/CONTINUE.

This RI design is separate from omission, whose selected presses cancel the
current attempt and reset withholding. It is also separate from WINDOW's
VI60/VI80 labels, which describe active-time percentages, and VI's free-running
uniform cycle schedule. The paper linked in the request is background context;
the trial-start buzzer and immediate collection here follow the requested RI
design rather than a claim that every paper timing detail is reproduced.

## Press records and compatibility

RI keeps the silent BATCH transport: no USB event output during the timed trial
or reward pulse. Both levers' debounced in-trial detections are retained in RAM,
then decoded, saved to a finalized MAT checkpoint, and acknowledged before the
next trial. The buffer holds 1,024 detections per trial; dropped-event counters
remain explicit. Intertrial presses are not timestamped.

`pressEvents` includes Arduino detection milliseconds, trial/session-relative
seconds, `PREARM`/`ARMED` phase, selected-lever and qualifying flags. RI result
columns add `ArmOffsetMs`, `ArmScheduledWithinTrial`, `ScheduleArmed`,
`HarvestOffsetMs`, `CollectionLatencyMs` and pre/post-arming counts. Planned
arming within the cap differs from actually reaching arming in an aborted
trial. Collection latency is arm-to-reinforced-press time; it is NaN without
reward. Host receipt times remain labeled as readout times.

Omission retains 100 earned rewards, the editable final time limit, immediate
selected-press clock reset at its default zero reset pause, and inactive-press
logging without reset. CSV/manual lever overrides, VI60/VI80 active-window
presets, video, priming checks, USB-diagnostic handling and optional Globus
launchers are preserved. The new standalone RI and VI scripts use the same
dispatcher and session functions as the dropdown.

MATLAB/UI and physical rig execution are unavailable in the authoring
environment. Included MATLAB tests are unexecuted here. Native controller
test results are reported separately; run a short rig session with your COM,
camera and output settings before data collection.
