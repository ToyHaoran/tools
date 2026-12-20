@echo off
rem ============================================================================
rem  check_versions.cmd - print the versions of every external tool used by
rem    install_miniconda.cmd / install_miniconda.ps1   (pwsh, powershell, curl,
rem                                                     winget, conda, python, pip)
rem    install_tmux.cmd      / install_tmux.ps1        (curl, psmux, tmux, pmux)
rem    install_zoxide.cmd    / install_zoxide.ps1      (curl, zoxide)
rem  Read-only: installs nothing, changes nothing. Double-click, or run it from
rem  a terminal, then read the table. Ends with "pause" so the window stays.
rem
rem  Paths below are the defaults of the installers - edit them if you used
rem  a different -BaseDir / -EnvName / -InstallDir.
rem ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

set "CONDA_BASE=D:\home\miniconda3"
set "CONDA_ENV=tools"
set "PSMUX_DIR=D:\home\psmux"
set "ZOXIDE_DIR=D:\home\zoxide"
set "ENV_PY=%CONDA_BASE%\envs\%CONDA_ENV%\python.exe"
set "TMP_OUT=%TEMP%\check_versions_%RANDOM%.tmp"

title check_versions
echo.
echo ======================= tool versions =======================
echo   date    : %DATE% %TIME%
for /f "delims=" %%V in ('ver') do echo   windows : %%V
echo   host    : %COMPUTERNAME% (user: %USERNAME%)
echo.

echo --- shells (script hosts + double-click launchers) -----------
call :probe "pwsh" pwsh.exe "--version" 1 "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" "%ProgramFiles%\PowerShell\7\pwsh.exe"
call :probe "powershell" powershell.exe "-NoLogo -NoProfile -Command $PSVersionTable.PSVersion.ToString()" 1 "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
echo.

echo --- download / install helpers -------------------------------
call :probe "curl" curl.exe "--version" 1 "%SystemRoot%\System32\curl.exe"
call :probe "winget" winget.exe "--version" 1 "%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe"
echo.

echo --- psmux / tmux ---------------------------------------------
call :probe "tmux" tmux.exe "-V" 2 "%PSMUX_DIR%\tmux.exe"
echo.

echo --- zoxide ----------------------------------------------------
call :probe "zoxide" zoxide.exe "--version" 1 "%ZOXIDE_DIR%\zoxide.exe"
echo.

pause
endlocal
exit /b 0


rem ============================================================================
rem  helpers
rem ============================================================================

rem :probe label exe-name "args" max-lines [fallback-path ...]
rem   looks the exe up on PATH first, then tries the fallback paths
:probe
set "P_LABEL=%~1"
set "P_NAME=%~2"
set "P_ARGS=%~3"
set "P_MAX=%~4"
if "%P_MAX%"=="" set "P_MAX=1"
rem remember the first fallback path - shown as a hint when nothing is found
set "P_FB=%~5"
set "P_EXE="
for /f "delims=" %%P in ('where %P_NAME% 2^>nul') do if not defined P_EXE set "P_EXE=%%P"
if defined P_EXE goto :probe_run
shift & shift & shift & shift
:probe_fb
if "%~1"=="" goto :probe_nf
if exist "%~1" set "P_EXE=%~1"
if defined P_EXE goto :probe_run
shift
goto :probe_fb
:probe_run
call :probe_file "%P_LABEL%" "%P_EXE%" "%P_ARGS%" "%P_MAX%"
exit /b 0
:probe_nf
call :row "%P_LABEL%" "(not found)" "%P_FB%"
exit /b 0

rem :probe_file label "exe-path" "args" max-lines
rem   runs "<exe> args", keeps the first <max-lines> output lines
:probe_file
set "PF_LABEL=%~1"
set "PF_EXE=%~2"
set "PF_ARGS=%~3"
set "PF_MAX=%~4"
if "%PF_MAX%"=="" set "PF_MAX=1"
if not exist "%PF_EXE%" goto :pf_nf
"%PF_EXE%" %PF_ARGS% > "%TMP_OUT%" 2>&1
set "PF_VER="
set "PF_N=0"
for /f "usebackq delims=" %%L in ("%TMP_OUT%") do (
    if !PF_N! LSS %PF_MAX% (
        if defined PF_VER (set "PF_VER=!PF_VER! / %%L") else set "PF_VER=%%L"
        set /a PF_N+=1
    )
)
del "%TMP_OUT%" >nul 2>nul
if not defined PF_VER set "PF_VER=(no version output)"
call :row "%PF_LABEL%" "!PF_VER!" "%PF_EXE%"
exit /b 0
:pf_nf
call :row "%PF_LABEL%" "(not found)" "%PF_EXE%"
exit /b 0

rem :row label "version text" ["exe path"]
rem   prints one aligned table row (label padded to 18 chars, text capped at 96)
:row
set "R_LABEL=%~1                  "
set "R_LABEL=!R_LABEL:~0,18!"
set "R_VER=%~2"
set "R_VER=!R_VER:~0,96!"
set "R_EXE=%~3"
if not defined R_EXE goto :row_plain
echo   !R_LABEL! !R_VER!   [!R_EXE!]
exit /b 0
:row_plain
echo   !R_LABEL! !R_VER!
exit /b 0
