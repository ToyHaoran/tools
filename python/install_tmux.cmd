@echo off
setlocal
set "SCRIPT=%~dp0install_tmux.ps1"

rem -InitConfig: also write a starter %USERPROFILE%\.psmux.conf when no psmux/tmux config exists yet
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -InitConfig %*
set "RC=%ERRORLEVEL%"

echo.
echo ExitCode=%RC%
echo.
pause
exit /b %RC%
