@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "monitor_python="
set "py_arg="

rem An explicit interpreter or an active Anaconda Prompt takes priority.
if defined LEVER_PYTHON (
    call :probe "%LEVER_PYTHON%"
    goto launch
)
if defined CONDA_PREFIX call :probe "%CONDA_PREFIX%\python.exe"
if defined monitor_python goto launch

rem Anaconda does not normally add Python to the system PATH.
for %%D in ("%USERPROFILE%" "%ProgramData%" "%LOCALAPPDATA%" "%ProgramFiles%") do (
    if not defined monitor_python call :probe "%%~D\anaconda3\python.exe"
    if not defined monitor_python call :probe "%%~D\miniconda3\python.exe"
)
if defined monitor_python goto launch

rem Search PATH only. Skip the Microsoft Store app execution shortcuts.
for /f "delims=" %%P in ('%SystemRoot%\System32\where.exe $PATH:py.exe $PATH:python.exe 2^>nul') do (
    if /i not "%%~dpP"=="%LOCALAPPDATA%\Microsoft\WindowsApps\" if not defined monitor_python call :probe "%%~fP"
)

:launch
if not defined monitor_python (
    echo Could not find a working Python 3.10 or newer.
    echo Open Anaconda Prompt and run this command:
    echo   python "%~dp0monitor.py" --open
    echo Check the active environment with python --version
    pause
    exit /b 1
)
echo Using "%monitor_python%" %py_arg%
"%monitor_python%" %py_arg% -B "%~dp0monitor.py" --open %*
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%

:probe
if not exist "%~1" exit /b
set "py_arg="
if /i "%~nx1"=="py.exe" set "py_arg=-3"
"%~1" %py_arg% -I -B -c "import sys, http.server; sys.exit(sys.version_info < (3, 10))" >nul 2>&1
if "%errorlevel%"=="0" set "monitor_python=%~1"
exit /b
