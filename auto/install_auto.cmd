@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "interactive="
set "action=%~1"
if defined action goto dispatch
set "interactive=1"

:menu
echo.
echo 1 PowerShell 7    2 Miniconda    3 tmux
echo 4 zoxide          5 versions     6 conda-fast    Q quit
choice /c 123456Q /n /m "Select: "
if errorlevel 7 exit /b 0
if not errorlevel 1 exit /b 1
for %%i in (%errorlevel%) do call :select %%i

:dispatch
for %%i in (help -h --help /?) do if /i "%action%"=="%%i" goto help
set "script="
set "opts="
if /i "%action%"=="miniconda" set "script=install_miniconda.ps1"
if /i "%action%"=="tmux" set "script=install_tmux.ps1"
if /i "%action%"=="tmux" set "opts=-InitConfig"
if /i "%action%"=="zoxide" set "script=install_zoxide.ps1"
if /i "%action%"=="conda-fast" set "script=install_conda_fast.ps1"
if /i "%action%"=="check" set "script=modules\Versions.ps1"
call :find_pwsh
if /i "%action%"=="pwsh7" goto bootstrap
if not defined script (
    echo Unknown command. Run "%~nx0 help".
    exit /b 1
)
if not defined PWSH (
    echo Run "%~nx0 pwsh7" first.
    goto failed
)

:options
if "%~2"=="" goto run
if /i "%~2"=="-InitConfig" if /i "%action%"=="tmux" goto next
set "opts=%opts% %2"
:next
shift /2
goto options

:run
"%PWSH%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0%script%" %opts%
goto finish

:bootstrap
if defined PWSH (
    echo PowerShell 7 already installed.
    goto success
)
if /i "%~2"=="-DryRun" goto preview
if /i "%~2"=="--dry-run" goto preview
set "wingetPath="
for %%i in (winget.exe) do set "wingetPath=%%~$PATH:i"
if not defined wingetPath set "wingetPath=%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe"
if not exist "%wingetPath%" (
    echo Install App Installer to enable winget.
    goto failed
)
"%wingetPath%" install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements
goto finish

:preview
echo [dry-run] winget install --id Microsoft.PowerShell
:success
set "rc=0"
goto report
:failed
set "rc=1"
goto report
:finish
set "rc=%errorlevel%"
:report
echo ExitCode=%rc%
if defined interactive goto menu
exit /b %rc%

:help
echo Usage: %~nx0 ^<pwsh7^|miniconda^|tmux^|zoxide^|conda-fast^|check^> [-DryRun] [options]
echo Without arguments, open the menu. See README.md for options.
exit /b 0

:select
if "%1"=="1" set "action=pwsh7"
if "%1"=="2" set "action=miniconda"
if "%1"=="3" set "action=tmux"
if "%1"=="4" set "action=zoxide"
if "%1"=="5" set "action=check"
if "%1"=="6" set "action=conda-fast"
exit /b 0

:find_pwsh
for %%i in (pwsh.exe) do set "PWSH=%%~$PATH:i"
for %%i in ("%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" "%ProgramFiles%\PowerShell\7\pwsh.exe" "%ProgramW6432%\PowerShell\7\pwsh.exe") do if not defined PWSH if exist "%%~i" set "PWSH=%%~i"
exit /b 0
