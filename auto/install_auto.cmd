@echo off
rem ============================================================================
rem  install_auto.cmd - single entry point for the installers in this folder.
rem
rem  Pure cmd on purpose: the "pwsh7" command has to work on a machine where
rem  PowerShell 7 is not installed yet. The other commands run the .ps1 scripts
rem  with pwsh 7 (install_miniconda.ps1 / install_tmux.ps1 / install_zoxide.ps1).
rem
rem  Usage:
rem      install_auto.cmd                    interactive menu (double-click);
rem                                          after an action the menu is shown again
rem                                          until "q" is entered
rem      install_auto.cmd pwsh7  [-DryRun]   install PowerShell 7 (winget) when missing; skipped when installed
rem      install_auto.cmd miniconda [-DryRun] [...]
rem      install_auto.cmd tmux      [-DryRun] [...]   (always adds -InitConfig)
rem      install_auto.cmd zoxide    [-DryRun] [...]
rem      install_auto.cmd conda-fast [-DryRun] [...]
rem                                          run install_conda_fast.ps1: regenerate the cached
rem                                          conda fast-start + rewrite the pwsh 7 profiles
rem      install_auto.cmd check              read-only: print pwsh / curl / winget / tmux / zoxide versions
rem      install_auto.cmd help
rem
rem  Extra options after the command are passed through to the .ps1 script.
rem  Every command ends with "ExitCode=<n>" (help excepted); no "pause" is used.
rem  With a command on the command line the script exits after that one command;
rem  without a command (double-click) it loops back to the menu until "q".
rem ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
set "RC=0"
set "DRYRUN="
set "INSTALLED_NOW="
set "USAGE_RC="
set "INTERACTIVE="

set "SUBCMD=%~1"
if not defined SUBCMD set "INTERACTIVE=1"
if not defined SUBCMD goto :menu
if /i "%SUBCMD%"=="pwsh7" goto :run_pwsh7
if /i "%SUBCMD%"=="miniconda" goto :run_miniconda
if /i "%SUBCMD%"=="tmux" goto :run_tmux
if /i "%SUBCMD%"=="zoxide" goto :run_zoxide
if /i "%SUBCMD%"=="conda-fast" goto :run_condafast
if /i "%SUBCMD%"=="check" goto :run_check
if /i "%SUBCMD%"=="help" goto :usage
if /i "%SUBCMD%"=="-h" goto :usage
if /i "%SUBCMD%"=="--help" goto :usage
if "%SUBCMD%"=="/?" goto :usage

set "USAGE_RC=1"
echo Unknown command: %SUBCMD%
goto :usage


rem ============================================================================
rem  menu (no arguments)
rem ============================================================================
:menu
set "DRYRUN="
set "INSTALLED_NOW="
title install_auto
echo.
echo ======================= D:\home\tools\auto =======================
echo   1  pwsh7       install PowerShell 7 ^(pwsh^) when missing
echo   2  miniconda   run install_miniconda.ps1
echo   3  tmux        run install_tmux.ps1 -InitConfig
echo   4  zoxide      run install_zoxide.ps1
echo   5  check       print tool versions ^(read-only^)
echo   6  conda-fast  regenerate the cached conda fast-start ^(after conda upgrade / miniconda^)
echo   q  quit
echo.
set "PICK="
set /p "PICK=Select [1-6, q]: "
if not defined PICK goto :menu_quit
set "PICK=%PICK: =%"
if not defined PICK goto :menu
if /i "%PICK%"=="q" goto :menu_quit
if "%PICK%"=="1" goto :run_pwsh7
if "%PICK%"=="2" goto :run_miniconda
if "%PICK%"=="3" goto :run_tmux
if "%PICK%"=="4" goto :run_zoxide
if "%PICK%"=="5" goto :run_check
if "%PICK%"=="6" goto :run_condafast
echo Invalid choice.
goto :menu

:menu_quit
endlocal & exit /b 0


rem ============================================================================
rem  pwsh7 - install PowerShell 7 (pwsh) with winget when it is missing
rem ============================================================================
:run_pwsh7
set "DRYRUN="
set "INSTALLED_NOW="
if /i "%~2"=="-DryRun" set "DRYRUN=1"
if /i "%~2"=="--dry-run" set "DRYRUN=1"
title install_auto - pwsh7
echo.
echo ================= PowerShell 7 (pwsh) setup =================
echo   date    : %DATE% %TIME%
echo   host    : %COMPUTERNAME% (user: %USERNAME%)
echo.

call :find_pwsh
if defined PWSH goto :pwsh7_report

echo   pwsh (PowerShell 7) : (not found)

if defined DRYRUN goto :pwsh7_dryrun

call :find_winget
if not defined WINGET goto :pwsh7_no_winget

echo.
echo Installing PowerShell 7 with winget ...
echo   %WINGET% install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
"%WINGET%" install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
set "RC=%ERRORLEVEL%"
echo winget exit=%RC%

rem the installer may have written new PATH entries - look in the usual places too
call :find_pwsh
if not defined PWSH goto :pwsh7_post_fail
set "INSTALLED_NOW=1"
goto :pwsh7_report

:pwsh7_no_winget
echo.
echo WARN: winget.exe not found - cannot install PowerShell 7 automatically.
echo       Install it manually from: https://github.com/PowerShell/PowerShell/releases
echo       Or install/update "App Installer" from the Microsoft Store to get winget.
set "RC=1"
goto :finish

:pwsh7_post_fail
echo.
echo WARN: pwsh.exe still not found after the winget install.
echo       Open a NEW terminal and run "%~nx0 pwsh7" again to verify.
if "%RC%"=="0" set "RC=1"
goto :finish

:pwsh7_dryrun
echo [dry-run] would run: winget install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
echo [dry-run] would then verify: pwsh --version
set "RC=0"
goto :finish

:pwsh7_report
set "TMPF=%TEMP%\auto_pwsh7_%RANDOM%.tmp"
"%PWSH%" --version > "%TMPF%" 2>&1
set "PWSH_VER="
for /f "usebackq delims=" %%L in ("%TMPF%") do if not defined PWSH_VER set "PWSH_VER=%%L"
del "%TMPF%" >nul 2>nul
if not defined PWSH_VER set "PWSH_VER=(no version output)"
echo   pwsh (PowerShell 7) : !PWSH_VER!   [!PWSH!]
if defined INSTALLED_NOW (
    echo   PowerShell 7 installed - open a NEW terminal to use it from PATH.
) else (
    echo   already installed - nothing to do. Upgrade: winget upgrade --id Microsoft.PowerShell
)
set "RC=0"
goto :finish

rem ============================================================================
rem  miniconda / tmux / zoxide / conda-fast - run the .ps1 script with pwsh 7
rem ============================================================================
:run_miniconda
title install_auto - miniconda
call :find_pwsh
if not defined PWSH goto :no_pwsh
"%PWSH%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%install_miniconda.ps1" %2 %3 %4 %5 %6 %7 %8 %9
set "RC=%ERRORLEVEL%"
goto :finish

:run_tmux
title install_auto - tmux
call :find_pwsh
if not defined PWSH goto :no_pwsh
"%PWSH%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%install_tmux.ps1" -InitConfig %2 %3 %4 %5 %6 %7 %8 %9
set "RC=%ERRORLEVEL%"
goto :finish

:run_zoxide
title install_auto - zoxide
call :find_pwsh
if not defined PWSH goto :no_pwsh
"%PWSH%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%install_zoxide.ps1" %2 %3 %4 %5 %6 %7 %8 %9
set "RC=%ERRORLEVEL%"
goto :finish

rem ============================================================================
rem  conda-fast - regenerate the cached conda fast-start (pwsh 7 profiles)
rem    install_conda_fast.ps1 runs "conda hook + conda activate <env>" ONCE, caches the
rem    result in Documents\PowerShell\conda-fast-start\conda-activate-<env>.ps1 and rewrites
rem    the pwsh 7 profiles to load that cache instead of spawning conda.exe (a Python
rem    process) twice per shell start (~2.4 s -> ~0.6 s).
rem    Re-run after: conda upgrade, env create/remove, install_miniconda.ps1 or
rem    "conda init pwsh" - those write the slow blocks back.
rem    Extra options (-DryRun, -EnvName, -BaseDir) are passed through to the .ps1 script.
rem    The script is the repo copy (git managed); an older copy in Documents is used only
rem    when the repo one is missing.
rem ============================================================================
:run_condafast
title install_auto - conda-fast
call :find_pwsh
if not defined PWSH goto :no_pwsh
set "FAST_PS1=%SCRIPT_DIR%install_conda_fast.ps1"
if not exist "%FAST_PS1%" set "FAST_PS1=%USERPROFILE%\Documents\PowerShell\conda-fast-start\gen.ps1"
if not exist "%FAST_PS1%" goto :condafast_missing
"%PWSH%" -NoProfile -ExecutionPolicy Bypass -File "%FAST_PS1%" %2 %3 %4 %5 %6 %7 %8 %9
set "RC=%ERRORLEVEL%"
goto :finish

:condafast_missing
echo.
echo conda fast-start script not found:
echo   %SCRIPT_DIR%install_conda_fast.ps1
echo   %USERPROFILE%\Documents\PowerShell\conda-fast-start\gen.ps1
echo Run "%~dp0%~nx0 miniconda" first, then "%~dp0%~nx0 conda-fast".
set "RC=1"
goto :finish

:no_pwsh
echo.
echo PowerShell 7 ^(pwsh^) is required but was not found.
echo Run "%~dp0%~nx0 pwsh7" first.
set "RC=1"
goto :finish


rem ============================================================================
rem  check - print the versions of every external tool used by the installers
rem ============================================================================
:run_check
set "PSMUX_DIR=D:\home\psmux"
set "ZOXIDE_DIR=D:\home\zoxide"
set "TMP_OUT=%TEMP%\auto_check_%RANDOM%.tmp"

title install_auto - check
echo.
echo ======================= tool versions =======================
echo   date    : %DATE% %TIME%
for /f "delims=" %%V in ('ver') do echo   windows : %%V
echo   host    : %COMPUTERNAME% (user: %USERNAME%)
echo.

echo --- shell (script host + double-click entry) -----------------
call :probe "pwsh" pwsh.exe "--version" 1 "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" "%ProgramFiles%\PowerShell\7\pwsh.exe"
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
set "RC=0"
goto :finish

rem ============================================================================
rem  finish: back to the menu (interactive) or exit with RC (command line) / help
rem ============================================================================
:finish
echo.
echo ExitCode=%RC%
echo.
if defined INTERACTIVE goto :menu
endlocal & exit /b %RC%

:usage
echo.
echo Usage: %~nx0 ^<command^> [options]
echo.
echo   pwsh7 [-DryRun]            install PowerShell 7 ^(pwsh^) when missing
echo   miniconda [-DryRun] [...]  run install_miniconda.ps1
echo   tmux [-DryRun] [...]       run install_tmux.ps1 -InitConfig
echo   zoxide [-DryRun] [...]     run install_zoxide.ps1
echo   conda-fast [-DryRun] [...] run install_conda_fast.ps1 ^(cached conda fast-start^)
echo   check                      print pwsh / curl / winget / tmux / zoxide versions
echo   help                       this text
echo.
echo Without a command an interactive menu is shown ^(double-click^); it returns
echo to the menu after every action and exits on "q".
echo Extra options after the command are passed to the .ps1 script.
echo.
if not defined USAGE_RC set "USAGE_RC=0"
endlocal & exit /b %USAGE_RC%


rem ============================================================================
rem  helpers
rem ============================================================================

rem :find_pwsh - locate pwsh.exe: PATH first, then the usual install locations
rem   (%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe = MSIX / Store app execution alias,
rem    %ProgramFiles%\PowerShell\7\pwsh.exe       = MSI install directory)
:find_pwsh
set "PWSH="
for /f "delims=" %%P in ('where pwsh.exe 2^>nul') do if not defined PWSH set "PWSH=%%P"
if not defined PWSH if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" set "PWSH=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe"
if not defined PWSH if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PWSH if defined ProgramW6432 if exist "%ProgramW6432%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramW6432%\PowerShell\7\pwsh.exe"
exit /b 0

rem :find_winget - locate winget.exe: PATH first, then the Store app execution alias
:find_winget
set "WINGET="
for /f "delims=" %%W in ('where winget.exe 2^>nul') do if not defined WINGET set "WINGET=%%W"
if not defined WINGET if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe" set "WINGET=%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe"
exit /b 0


rem ============================================================================
rem  probe helpers for the "check" command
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

