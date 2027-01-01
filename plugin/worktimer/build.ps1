param($Include='D:\home\TrafficMonitor-1.86\include', $Zig="$env:TEMP\WorkTimerZig\ziglang\zig.exe")
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    if (!(Test-Path $Zig)) { $Zig='zig' }
    & $Zig rc /c 65001 /fo Input.res Input.rc
    if ($LASTEXITCODE) { throw 'Resource build failed' }
    & $Zig cc -std=c++17 -O2 -fno-exceptions -fno-rtti -shared -I $Include WorkTimer.cpp Input.res -luser32 -lgdi32 -lwinmm -o WorkTimer.dll
    if ($LASTEXITCODE) { throw 'DLL build failed' }
} finally { Pop-Location }