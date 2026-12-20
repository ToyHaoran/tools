@echo off
setlocal
set "SCRIPT=%~dp0install_miniconda.ps1"

rem Prefer PowerShell 7 (pwsh), fall back to Windows PowerShell 5.1
set "PS=powershell.exe"
where pwsh.exe >nul 2>nul && set "PS=pwsh.exe"

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"

echo.
echo ExitCode=%RC%
echo.
pause
exit /b %RC%
