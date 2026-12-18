@echo off
setlocal
cd /d "%~dp0"
where py >nul 2>&1
if errorlevel 1 (
    python -B monitor.py --open %*
) else (
    py -3 -B monitor.py --open %*
)
if errorlevel 1 pause
