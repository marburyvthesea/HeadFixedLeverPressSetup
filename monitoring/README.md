# Lever Monitor

Watch the latest lever session in a browser on a computer or phone. This standalone folder works with the seven-task MATLAB GUI in [LeverPress-GUI-CRF-complete](../LeverPress-GUI-CRF-complete/). You can copy just the `monitoring` folder to the acquisition computer.

The monitor opens only the existing `serial.log` for reading. It never opens the COM port, sends controller commands, writes session files, or reads video or MAT files. MATLAB, firmware and experiment settings stay unchanged. All web assets are local. No Python packages, database, accounts or cloud service are required.

## Start on Windows

1. Use Python 3.10 or newer. Anaconda and Miniconda include Python. Check the version with `python --version` in **Anaconda Prompt**.
2. Double-click **start_monitor.cmd** in this folder. It opens [the dashboard](http://127.0.0.1:8765/) and follows `D:\Data\JJM\HeadFixedLeverPress`, the GUI default. Keep the console window open.
3. Start the GUI as usual, or open the dashboard during an existing session. The page checks for changes every two seconds while visible. To stop monitoring, press **Ctrl+C** in the console. This leaves the experiment running.

### Using Anaconda

Double-clicking the launcher checks common Anaconda and Miniconda locations under your user profile, ProgramData, LocalAppData and Program Files. It also works from an activated Conda environment. There is no need to change your Windows PATH or Microsoft Store settings.

If you see a Python shortcut error or installed Anaconda in a custom location, open **Anaconda Prompt** from Start. Type `python` followed by a space, drag `monitor.py` from the extracted folder into the prompt, then type a space and `--open`. Press Enter. For example, if you extracted the folder into Downloads, you can run the following commands.

~~~bat
cd /d "%USERPROFILE%\Downloads\monitoring"
python monitor.py --open
~~~

To use a different environment, run `conda activate myenv` first, substituting your environment name. You can also set `LEVER_PYTHON` to the full path to a trusted `python.exe` to override launcher discovery.

### Try a demo

Run the following in Anaconda Prompt or PowerShell from this folder. The **Demo** badge identifies synthetic window trials generated in memory. Close the demo before using the same port for real data.

~~~powershell
.\start_monitor.cmd --demo
~~~

### Choose a different source

Use the parent folder you selected as the GUI output location to follow new sessions automatically.

~~~powershell
.\start_monitor.cmd --root "E:\My lever data"
~~~

Use one log to pin a session, including a completed or copied session.

~~~powershell
.\start_monitor.cmd --file "E:\My lever data\M024_20260610_141533_016\serial.log"
~~~

On macOS or Linux, substitute `python3 monitor.py --open` for `.\start_monitor.cmd` and pass your local path. Use `--port 8766` to select another port if needed.

- The default search checks the immediate subfolders named `<mouseID>_yyyyMMdd_HHmmss_SSS` and chooses the newest folder timestamp with a log, even if it already stopped. An existing `serial.log` directly inside the specified folder takes priority. For independent rigs use separate roots and ports.
- The first visit reads the log from the beginning. Later visits check for new bytes, waiting for a newline before counting a record. It retries missing or unreadable files and resets on a new session, replacement or detected truncation. Use the real local directory. The watcher rejects links and Windows junctions at the selected folder or file.
- A historical session can appear immediately. Check the mouse, folder and last entry before interpreting the display.

### iPhone access

By default only the acquisition computer can connect. No network or firewall settings are changed. To listen on one specific trusted network interface, use that computer's actual IPv4 address. For example, if the address is `192.168.1.25`, run the command below and open `http://192.168.1.25:8765/` in Safari from a device that can reach it. Use Safari’s **Share → Add to Home Screen** for a shortcut.

~~~powershell
.\start_monitor.cmd --host 192.168.1.25
~~~

**Privacy** — The built-in server uses plain HTTP with no authentication. Anyone who can reach its listening address can see mouse IDs, folder names, times and session summaries. Use only on a trusted, access-controlled network. Never expose this port to the public internet. No Tailscale configuration is included.

## Read the display

**Connected** refers to the browser’s connection to the monitor. **Started** means the controller acknowledged START. **Stopped** means it acknowledged STOP after a start. The initial connection handshake and any recovered trial from an earlier session are excluded. A stop does not certify that MATLAB finished saving files.

**Log span** runs from the start timestamp to the last record or acknowledged stop. Times come from the acquisition computer’s MATLAB log. If the local time format is unrecognized the page still shows the raw timestamp and omits derived times. After two minutes without a timestamped entry in a started session the badge reads **No recent entries**. Silence alone cannot diagnose a stall. Quiet intervals and buffering are expected. There is no heartbeat, video check or background push notification.

| GUI mode | What changes the counts |
| --- | --- |
| Full trial, random window, RI, CRF | MATLAB retrieves a buffered trial or cycle, saves it and receives `ACK_BATCH`. Press totals use `COUNTS` once per acknowledged batch. The board can be silent throughout a trial. CRF can wait indefinitely for a press. |
| Immediate | Each `PRESS` records one lever press. The selected lever count and valve command count can differ. |
| Omission | `OMISSION_PRESS` counts a press. The paired legacy reset message is excluded. Completed intervals include resets. Time and reward limits appear when acknowledged and enabled. |
| Variable interval | `VI_PRESS` can earn a reward before the valve command arrives. The display counts a reward only on `VI_REWARD` and tracks cancellations separately. |

**Rewards** count valve commands. The rig does not measure flow. Buffered press counts include acknowledged incomplete trials, while the rewarded-trial percentage uses completed trials. Presses between trials are absent in buffered modes. The chart covers the last 20 or 60 records, including zero-press trials. Tap a bar or use the arrows for exact counts. The legend covers the whole session.

If progress seems delayed, first check whether new complete lines are visible to another reader while MATLAB is running. In PowerShell, use `Get-Content -LiteralPath 'path\to\serial.log' -Tail 5 -Wait` with your actual file. Windows sharing rules, MATLAB buffering and the task protocol can delay visibility. The monitor cannot force a flush. Use the GUI and saved data to confirm the experiment outcome.

## Verify

From this folder, run the tests with Python’s standard library. The HTTP checks use an ephemeral loopback port and synthetic logs. They require no connected hardware.

~~~powershell
python -B -m unittest discover -s tests -v
~~~
