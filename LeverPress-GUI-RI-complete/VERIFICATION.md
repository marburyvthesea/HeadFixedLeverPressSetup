# Verification for the RI GUI compatibility update

Prepared 7 December 2026. This bundle combines the delivered omission-limit GUI
with RI/VI changes read from `feature/buffered-task-gui` at commit
`1c9bac55b6d6bf408ca895073a578183f331d2ee`. It is a complete download;
publication of this merged bundle to GitHub has not been performed.

The linked Frontiers article could not be retrieved in this environment, so
its exact methods and parameters were not independently verified. This update
implements the user's explicit RI specification (trial-onset cue, silent
constant-hazard arming, immediate collection), rather than claiming exact
replication of that paper.

## Executed checks

All four native C++ suites compiled and passed with:

```sh
g++ -std=c++17 -O1 -Wall -Wextra -Werror -pedantic -I tests tests/<suite>_controller_test.cpp -o /tmp/check
/tmp/check
```

| Suite | Coverage |
| --- | --- |
| `batch` | Full-trial and active-window timing, silent capture, read/retry/recovery, overflow and legacy tasks |
| `gui` | Lever readback, priming, 275 ms pulse, omission active-only resets, exact 100 rewards, final time cutoff and mode isolation |
| `ri` | Configuration, constant arming hazard, silent arming, immediate active-press harvest, early/inactive presses, held lever, cap, rollover and silent buffered readout |
| `vi` | Separate cycle schedule, reward delay, timeout, cancellations, STOP and rollover |

The RI sampling test used 400,000 draws. For a 30 s mean it observed a
30.0998 s sample mean; normalized hazard in twelve quarter-mean bins ranged
from 0.981 to 1.004. With a 120 s cap, 1.832% of draws never armed, compared
with the expected `exp(-4) = 1.83156%`.

The four original standalone scripts are byte-for-byte identical to the prior
complete omission-limit bundle. CSV lookup, window-preset, USB-diagnostic and
Globus helper implementations are also unchanged. Their shared dispatcher,
runners and decoder were updated to accept the new task modes.

All 33 MATLAB `.m` files passed an independent syntax parse with MISS_HIT Core
0.9.44 in MATLAB 2021a language mode (`--no-style`). This is a static syntax
check, not MATLAB execution.

## Checks requiring the rig

MATLAB, Image Acquisition Toolbox, Arduino board compilation and physical
lever/camera/valve tests were unavailable here. Included MATLAB tests cover
actual runners through mock serial endpoints, decoding, recovery, GUI controls,
CSV/presets, and resource cleanup, but have not been executed here.

After uploading the single included sketch, use your local COM/output settings
and run a short session of each task you need. Confirm active-lever selection,
reward timing, saved `results`/`pressEvents`, and STOP. For RI, confirm the
onset buzzer, absence of an arming cue, immediate collection after availability,
and saved PREARM/ARMED timestamps. Continue to use the same sketch when changing
tasks.

RI's open-interval random mapping now uses double precision to avoid a float
endpoint rounding to 1. Seeded schedules repeat within this version; exact
millisecond draws can differ from the earlier remote float implementation.
