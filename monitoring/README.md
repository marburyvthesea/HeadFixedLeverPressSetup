# Lever Monitor

Watch the latest lever session in a browser on a computer or phone. This standalone folder works with the seven-task MATLAB GUI in [LeverPress-GUI-CRF-complete](../LeverPress-GUI-CRF-complete/). You can copy just the `monitoring` folder to the acquisition computer.

The monitor reads `serial.log` and, only with the optional video flag, the matching session AVI. It never opens the COM port or camera, sends controller commands, writes session files, or reads MAT files. MATLAB, firmware and experiment settings stay unchanged. The default dashboard uses only the Python standard library and local web assets.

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

### Optional video preview

1. Select **Record session video** in the existing GUI. **Show live video** by itself does not create a recording.
2. Double-click **start_monitor_video.cmd** for a local preview, or run the following from this folder in Anaconda Prompt. If you already have a monitor running on the same port, stop just that monitor with **Ctrl+C** first.

~~~bat
python monitor.py --video --open
~~~

3. Open **Video preview** in the dashboard. Choose two snapshots per second, one per second, or one every five seconds. Closing the panel or hiding the page pauses that viewer's requests. Starting the regular launcher without `--video` disables the image endpoint entirely.

Preview requires Pillow. If the local AVI check v2 displayed an image, you already have it in that Python environment. Otherwise use `conda install pillow` in the environment you will run the monitor from. The in-memory demo has no recording.

Only `<mouseID>_T.avi` next to the selected `serial.log` in a timestamped GUI folder is eligible. This may be the most recent **completed** session. The reader works with a blank AVI header, skips incomplete JPEGs, and shares up to two samples per second across viewers. It reads a limited window near the end of the file and re-encodes grayscale snapshots up to 480 × 360 in memory. The full recording is never served. A missing or locked video does not stop log updates.

The preview shows the most recent readable frame, which can lag behind the camera. The time shown is when the browser received a snapshot. **No newer frame** measures how long the monitor has seen the same frame, not the actual camera delay. Do not use the preview for behavioral timing or to confirm recording health.

### iPhone access

By default only the acquisition computer can connect. No network or firewall settings are changed. To listen on one specific trusted network interface, use that computer's actual IPv4 address. For example, if the address is `192.168.1.25`, run the command below and open `http://192.168.1.25:8765/` in Safari from a device that can reach it. Use Safari’s **Share → Add to Home Screen** for a shortcut.

~~~powershell
.\start_monitor.cmd --host 192.168.1.25
~~~

**Privacy** — The basic log-only server has no authentication. Anyone who can reach its address can see mouse IDs, folder names, times and session summaries. Never expose the port to the public internet.

For phone video, use a trusted encrypted connection such as an approved Tailscale network. Launch with `python monitor.py --video --host YOUR_PC_VPN_IP`, replacing the last argument with the acquisition PC's actual VPN IPv4 address. Open the printed address in Safari. When video is enabled on a non-loopback address, the whole dashboard requires username `viewer` and the temporary password printed in the monitor console. Restarting the monitor changes the password. Anyone with access and the password can request images even when your own panel is closed.

The browser login uses HTTP Basic authentication. **HTTP alone does not encrypt the password or images.** Keep the service local until you have an encrypted network path. The monitor does not configure Tailscale, port forwarding or firewall rules.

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
