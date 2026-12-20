@echo off
setlocal
set "SCRIPT=%~dp0install_miniconda.ps1"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"

echo.
echo ExitCode=%RC%
echo.
pause
exit /b %RC%
