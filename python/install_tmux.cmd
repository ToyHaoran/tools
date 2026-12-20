@echo off
setlocal
set "SCRIPT=%~dp0install_tmux.ps1"

rem -InitConfig: also write a starter %USERPROFILE%\.psmux.conf when no psmux/tmux config exists yet
rem Prefer PowerShell 7 (pwsh), fall back to Windows PowerShell 5.1
set "PS=powershell.exe"
where pwsh.exe >nul 2>nul && set "PS=pwsh.exe"

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -InitConfig %*
set "RC=%ERRORLEVEL%"

echo.
echo ExitCode=%RC%
echo.
pause
exit /b %RC%
