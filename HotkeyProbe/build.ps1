param([string]$Zig="zig")
$ErrorActionPreference="Stop"
Set-Location $PSScriptRoot
foreach($arch in "x86_64","x86"){
 $bits=if($arch -eq "x86"){32}else{64}
 & $Zig cc -target "$arch-windows-gnu" -shared -Os -s -nostdlib -isystem (Join-Path (Split-Path $Zig) "lib\libc\include\any-windows-any") observe.c "$arch.def" -luser32 -lkernel32  -o "Observe$bits.dll"
 if($LASTEXITCODE){throw "DLL build failed"}
}
$csc="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $csc /nologo /target:winexe /platform:x86 /out:Probe32.exe Probe.cs
if($LASTEXITCODE){throw "x86 build failed"}
$manifest=Join-Path $PSScriptRoot "HotkeyProbe.manifest"
@"
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security><requestedPrivileges>
      <requestedExecutionLevel level="requireAdministrator" uiAccess="false"/>
    </requestedPrivileges></security>
  </trustInfo>
</assembly>
"@ | Set-Content -LiteralPath $manifest -Encoding ascii
& $csc /nologo /target:winexe /platform:x64 /win32manifest:HotkeyProbe.manifest /resource:Observe64.dll /resource:Observe32.dll /resource:Probe32.exe /out:HotkeyProbe.exe Probe.cs
if($LASTEXITCODE){throw "x64 build failed"}

