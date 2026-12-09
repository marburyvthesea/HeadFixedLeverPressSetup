# Globus script controls

The main GUI has a **Globus transfers...** button below the video display.
Opening it configures and monitors scripts; it runs nothing automatically.
This is a MATLAB-only addition. Your current unified Arduino sketch and its
water-pulse setting stay as they are.

## Where the command and data go

- The lever GUI runs on the New 2p Room Windows PC.
- In **Mac through SSH** mode, that PC asks the Mac to run its existing scripts
  using the Mac's existing Globus installation and authenticated login.
- The transfer data still goes from the Windows Globus Connect Personal
  collection to FSMResfiles, then from FSMResfiles to Quest. SSH carries the
  command and output, not the dataset.
- Your Northwestern NetID is `jma819`. The Mac SSH address additionally needs
  the Mac's login account and hostname/IP, such as `johnmarshall@MacBook.local`.
  Enter the actual address from the Mac; the GUI does not guess it from NetID.

Keep Globus Connect Personal online on the Windows source PC. Keep the Mac
awake and reachable while its launcher runs. The launcher does not install
Globus or authenticate a new identity.

## Configure once

1. Open **Globus transfers...**, leaving **Mac through SSH** selected.
2. Enter the Mac's **user@host** and SSH port (normally 22). On the Mac, System
   Settings -> General -> Sharing -> Remote Login shows its remote-login
   details. Remote Login must be enabled for the selected Mac account.
3. Use an existing SSH key/agent that lets Windows connect without a password
   prompt. An optional identity-file path selects a private-key file already
   on Windows; the GUI does not read or save its contents.
4. Establish/test SSH from Windows Terminal once, accepting a host key only
   after checking the Mac's identity. The GUI retains normal SSH host-key
   checking and uses BatchMode, so unknown hosts/password prompts fail into
   the log rather than freezing MATLAB.
5. Keep or edit the supplied absolute Mac script paths:

   ```text
   /Users/johnmarshall/Documents/MATLAB/HeadFixedLeverPressSetup/scripts/sync_2p_room_to_fsmresfiles.sh
   /Users/johnmarshall/Documents/MATLAB/HeadFixedLeverPressSetup/scripts/sync_fsmresfiles_to_quest.sh
   ```

6. **Additional PATH folders** can include absolute folders containing the
   Mac's Globus CLI. Homebrew defaults are supplied. If your CLI is under
   `/Users/johnmarshall/.local/bin`, add that absolute folder. This field is
   treated as literal PATH text; shell variable/tilde expansion is not applied.
7. Click **Apply settings**. Settings are saved in MATLAB preferences on the
   GUI computer. No password, Globus token, or private-key content is stored.

The SSH executable is Windows' `ssh` by default. If it is not on PATH, enter
its actual executable path. **Local Bash on this computer** is also available
for a machine where the scripts and authenticated tools are already installed;
configure local executable/script paths before using it.

## Run manually

Choose either script or **Both scripts, in order**, then **Run selected scripts**.
For Both, both files are checked before starting, and the shell uses the same
`first-script && second-script` rule you supplied. A failed first script prevents
the second script from launching. The existing scripts retain endpoint paths,
sync options and AVI rules. Their contents are not copied or rewritten here.

Scripts run in a separate process. The GUI remains responsive and shows the
launcher log, exit status and log-file path. Each run also creates a JSON request/
status record. Logs go under the latest session's `transfer_logs` folder, or
under the GUI folder if there has not yet been a session.

Acquisition and another launcher cannot run simultaneously. **Start session**
is disabled while the launcher is active. Hardware diagnostics remain separate
from script execution. The transfer window can be reopened to monitor the job.

## Optional execution after saving

Select the sequence and check **Run this sequence automatically after a saved
session**, then Apply. The main button indicates that automatic mode is enabled.
Auto mode is off by default and cannot be enabled with an incomplete SSH address.

Automatic execution starts only after the session runner has returned, its
serial/camera cleanup and final saves are done, STOP is confirmed, the session
actually started, and its MAT file exists with no session/export error. A session
cancelled before START or ending with an error does not trigger a launch.

This applies to normal completion or the **Stop session** button while the GUI
remains open. Closing the main GUI stops/saves the session but skips starting
a new automatic launcher during shutdown.

Closing the transfer window does not stop an already-started launcher. Closing
the main GUI closes its monitoring window but does not request cancellation of
that job. Keep MATLAB open until the launcher finishes if you need its local
SSH/Bash process and status monitor to remain available.

## Script completion and Globus completion

**Scripts finished (exit 0)** means those script processes ended successfully.
It does not prove a cloud Globus task finished if a script only submits a task.
For a two-hop transfer, the first script must wait for the Windows -> FSMResfiles
Globus task to finish successfully before it exits and starts the Quest script.
We could not inspect your Mac's script files here, so that wait behavior is
unverified. Check their Globus task IDs/logs, or provide the scripts for review.

**Stop launcher** stops the local SSH/Bash launcher. Already-submitted Globus
tasks and child processes may continue. Verify their state in Globus before
retrying; the GUI does not automatically retry a failed/cancelled launch.

## Verification

No real SSH connection or Globus transfer was run during implementation.
Independent shell tests with fake scripts passed for quoting, paths containing
spaces/apostrophes, command-injection literals, ordering, first-script failure,
and preflight rejection of a missing second script.

MATLAB tests are included:

```matlab
addpath('tests');
test_globus_launcher
test_globus_transfer_window
```

The backend test uses temporary fake local scripts on Unix with a Java-enabled
MATLAB. The transfer-window test uses a fake controller and runs no scripts.
MATLAB/Java/UI execution and your actual Mac SSH/Globus setup remain untested
in this authoring environment.
