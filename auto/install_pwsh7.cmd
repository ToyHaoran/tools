@echo off
rem ============================================================================
rem  install_pwsh7.cmd - make sure PowerShell 7 (pwsh) is installed.
rem
rem  This is the bootstrap script of this folder: it is pure cmd, so it also
rem  runs on a machine where PowerShell 7 is not installed yet. The other
rem  installers here require pwsh 7 (their .cmd launchers point to this file).
rem
rem    - pwsh already found (PATH, %LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe,
rem      %ProgramFiles%\PowerShell\7\pwsh.exe) -> print the version and skip
rem      (idempotent, safe to double-click / re-run)
rem    - otherwise install it with winget:  Microsoft.PowerShell (silent)
rem    - winget missing -> WARN + manual download link, exit code 1
rem
rem  Usage: double-click, or:
rem      install_pwsh7.cmd [-DryRun]
rem    -DryRun / --dry-run : print what would be done, install nothing
rem ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

set "DRYRUN="
set "INSTALLED_NOW="
set "RC=0"
if /i "%~1"=="-DryRun" set "DRYRUN=1"
if /i "%~1"=="--dry-run" set "DRYRUN=1"

title install_pwsh7
echo.
echo ================= PowerShell 7 (pwsh) setup =================
echo   date    : %DATE% %TIME%
echo   host    : %COMPUTERNAME% (user: %USERNAME%)
echo.

call :find_pwsh
if defined PWSH goto :report

echo   pwsh (PowerShell 7) : (not found)

if defined DRYRUN goto :dryrun

call :find_winget
if not defined WINGET goto :no_winget

echo.
echo Installing PowerShell 7 with winget ...
echo   %WINGET% install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
"%WINGET%" install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
set "RC=%ERRORLEVEL%"
echo winget exit=%RC%

rem the installer may have written new PATH entries - look in the usual places too
call :find_pwsh
if not defined PWSH goto :post_fail
set "INSTALLED_NOW=1"
goto :report

:no_winget
echo.
echo WARN: winget.exe not found - cannot install PowerShell 7 automatically.
echo       Install it manually from: https://github.com/PowerShell/PowerShell/releases
echo       Or install/update "App Installer" from the Microsoft Store to get winget.
set "RC=1"
goto :done

:post_fail
echo.
echo WARN: pwsh.exe still not found after the winget install.
echo       Open a NEW terminal and run this script again to verify.
if "%RC%"=="0" set "RC=1"
goto :done

:dryrun
echo [dry-run] would run: winget install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
echo [dry-run] would then verify: pwsh --version
set "RC=0"
goto :done

:report
set "TMPF=%TEMP%\install_pwsh7_%RANDOM%.tmp"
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
goto :done

:done
echo.
echo ExitCode=%RC%
echo.
pause
exit /b %RC%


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
