@echo off
setlocal
set "SCRIPT=%~dp0install_tmux.ps1"

rem -InitConfig: also write a starter %USERPROFILE%\.psmux.conf when no psmux/tmux config exists yet
rem PowerShell 7 (pwsh) only - run install_pwsh7.cmd first when pwsh is missing
set "PS="
where pwsh.exe >nul 2>nul && set "PS=pwsh.exe"
if not defined PS if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" set "PS=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe"
if not defined PS if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PS=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PS if defined ProgramW6432 if exist "%ProgramW6432%\PowerShell\7\pwsh.exe" set "PS=%ProgramW6432%\PowerShell\7\pwsh.exe"
if not defined PS (
    echo PowerShell 7 ^(pwsh^) is required but was not found.
    echo Run install_pwsh7.cmd first: "%~dp0install_pwsh7.cmd"
    echo.
    pause
    exit /b 1
)

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -InitConfig %*
set "RC=%ERRORLEVEL%"

echo.
echo ExitCode=%RC%
echo.
pause
exit /b %RC%
