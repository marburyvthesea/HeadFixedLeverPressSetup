# Verification notes for the CRF GUI update

Prepared 9 December 2026. This bundle adds cued continuous reinforcement to the
working complete RI GUI from `experiment/buffered-trial-logging` at commit
`e42ca1c43676967418d9c9704540c942323b9e1e`. The latest supplied 250 ms valve pulse
and `D:\Data\JJM\HeadFixedLeverPress` output default are retained.

## Controller checks

Native C++ test suites are provided for the existing tasks and CRF. Commands are:

```sh
g++ -std=c++17 -O1 -Wall -Wextra -Werror -pedantic -I tests tests/<suite>_controller_test.cpp -o /tmp/check
/tmp/check
```

Use suites `batch`, `gui`, `ri`, `vi` and `crf`. The new CRF checks cover immediate
active-press collection, the onset buzzer, selected-lever rules, pulse/pause
re-arming, held/cooldown presses, silent capture, STOP, retention and long waits.
The existing suites cover omission limits, priming and the original tasks.
All five suites compiled and passed with the strict command above. Independent
review also rebuilt and passed them. CRF tests include 100 reward cycles with
no cycle 101 when the host withholds CONTINUE, a wait longer than one hour,
immediate collection during the tone without truncating it, and 0/1/2-second
pause settings measured after valve closure. The new protocol preserves silent
capture and unacknowledged snapshots across STOP/reconfiguration attempts.

All 35 MATLAB files passed an independent MISS_HIT Core 0.9.44 syntax parse in
MATLAB 2021a language mode (`--no-style`). This does not execute MATLAB or GUI
callbacks and does not replace a rig test.

The five other standalone task scripts and the live runner, CSV lookup,
active-window preset, USB-diagnostic and Globus helper implementations remain
unchanged from the delivered RI bundle. Shared defaults, dispatch, buffered
runner/decoder and firmware now also accept CRF. The buffered decoder also
checks that a rewarded RI/CRF cycle ends at its captured qualifying press.
On 10 December, RI-only defaults and its standalone script were updated to a
15-second mean and 90-second cap; the GUI expectations were updated and syntax
checked. RI's displayed unarmed percentage now uses two decimal places.

This update is supplied in `LeverPress-GUI-CRF-complete/` on the repository's
`experiment/buffered-trial-logging` branch, alongside the prior GUI versions.

## MATLAB and rig checks

MATLAB and the physical lever/camera/valve rig are unavailable in the authoring
environment. Included MATLAB tests are unexecuted here. The new
`test_gui_crf_mode` checks separate CRF controls, 100-reward defaults, adjustable
pause, manual lever choice, the D: output default and existing-task isolation.
Runner and decoder tests use mock serial endpoints that refuse physical ports.

After uploading the single included sketch, confirm the reported valve pulse,
COM/output settings and selected lever. Run a short CRF session and verify:

- Each buzzer immediately starts availability; there is no arming wait.
- A fresh active-lever press commands water immediately, including during tone.
- Inactive presses earn nothing and do not change timing.
- The next cue follows valve closure, the configured pause and saved readout.
- Holding or pressing during cooldown does not queue a later automatic reward.
- MAT/CSV timestamps, reward/session limits and Stop are recorded correctly.

Check every other task used on the rig through its existing controls. The same
firmware remains installed when changing task types. CRF saves both levers while
armed; pulse/pause detections are ignored and are not timestamped.

The RI scientific reference was not independently retrieved during its earlier
implementation. RI retains the user's explicit onset-cue, silent arming and
immediate-collection design. This CRF addition does not alter RI or claim exact
replication of that paper.
