@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0" || exit /b 1
set "sdk=%TEMP%\lct-sdk\dotnet.exe"
if not exist "%sdk%" set "sdk=dotnet"
set "output=bin\LiveCaptionsTranslator.exe"

"%sdk%" --version >nul 2>&1
if errorlevel 1 (
    echo 未找到可用的 .NET SDK，请安装 .NET 8 SDK 后重试。
    goto failed
)

echo 正在生成 Windows x64 单文件 EXE...
"%sdk%" publish "LiveCaptionsTranslator.csproj" -c Release -r win-x64
if errorlevel 1 goto failed
if not exist "%output%" goto failed

echo 生成成功！文件位置为 "%CD%\%output%"
if exist ".\obj\" (
    rmdir /s /q ".\obj"
    if exist ".\obj\" (
        echo EXE 已生成，但 obj 未能完全清理，请检查文件是否被占用。
        if /i not "%~1"=="--no-pause" pause
        exit /b 1
    )
    echo 已清理 obj 文件夹。
)
if /i not "%~1"=="--no-pause" pause
exit /b 0

:failed
echo 生成失败。若 EXE 被占用，请先从系统托盘退出字幕工具再重试。
if /i not "%~1"=="--no-pause" pause
exit /b 1
