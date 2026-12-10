# Current complete lever-task GUI

Use `LeverPress-GUI-CRF-complete/leverTaskGUI.m` for all seven task choices, including cued continuous reinforcement (CRF). Keep MATLAB Current Folder in that folder so its matching helpers are used.

Upload `LeverPress-GUI-CRF-complete/leverTaskControllerWindow/leverTaskControllerWindow.ino` once to add CRF; the same unified firmware runs every task. It preserves the current 250 ms valve pulse. Data default to `D:\Data\JJM\HeadFixedLeverPress`.

RI defaults are a 15-second mean arming wait and 90-second maximum trial duration in both the RI and CRF GUI folders and their standalone RI scripts. These timing inputs remain editable; changing them requires no firmware upload.

Earlier GUI directories and ZIPs are retained as older versions. Use the source folder above after pulling rather than extracting an older archive.

Native controller suites and MATLAB syntax checks passed; MATLAB/physical-rig execution remains untested. See `LeverPress-GUI-CRF-complete/VERIFICATION.md`.
