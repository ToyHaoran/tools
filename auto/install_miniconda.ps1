#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$BaseDir = 'D:\home\miniconda3',
    [ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$')][string]$EnvName = 'tools',
    [string]$PythonVersion = '3.12',
    [string]$InstallerUrl = 'https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe',
    [string]$DownloadDir = (Join-Path $env:TEMP 'miniconda_setup'),
    [switch]$DryRun,
    [switch]$CleanCache,
    [switch]$KeepInstaller,
    [switch]$SkipPathUpdate
)

$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot\modules\Installer.psm1"
Initialize-Installer -Name miniconda -DryRun:$DryRun

function Get-RemoteSize {
    param([string]$Url)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) { return $null }
    $r = Invoke-Native $curl.Source @('-s', '-I', '-L', '--max-time', '30', $Url)
    $size = $null
    foreach ($l in $r.Output) {
        if ($l -match '^Content-Length:\s*(\d+)\s*$') { $size = [int64]$Matches[1] }
    }
    return $size
}

if (-not [Environment]::Is64BitOperatingSystem) { throw '64-bit Windows is required' }
if ($BaseDir -match '\s') { throw ("BaseDir must not contain spaces (NSIS /D= limitation): " + $BaseDir) }

$condaExe = Join-Path $BaseDir 'Scripts\conda.exe'
$envDir = Join-Path (Join-Path $BaseDir 'envs') $EnvName
$envPy = Join-Path $envDir 'python.exe'

if (Test-Path -LiteralPath $condaExe) {
    Write-Log ("Miniconda already installed at " + $BaseDir + " (skip download/install)")
} elseif ($DryRun) {
    Write-Log ("[dry-run] would download " + $InstallerUrl)
    Write-Log ("[dry-run] would install silently: /InstallationType=JustMe /RegisterPython=0 /AddToPath=0 /S /D=" + $BaseDir)
} else {
    $fileName = Split-Path -Leaf ($InstallerUrl -split '\?')[0]
    $exe = Join-Path $DownloadDir $fileName
    $expected = Get-RemoteSize $InstallerUrl
    Save-Download -Url $InstallerUrl -Dest $exe -Size $expected
    Write-Log ("Installing Miniconda silently to " + $BaseDir + " ...")
    $argLine = "/InstallationType=JustMe /RegisterPython=0 /AddToPath=0 /S /D=$BaseDir"
    $p = Start-Process -FilePath $exe -ArgumentList $argLine -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode) { throw "Miniconda installer failed: $($p.ExitCode)" }
    if (-not (Test-Path -LiteralPath $condaExe)) { throw ("install failed, not found: " + $condaExe) }
    if (-not $KeepInstaller) {
        Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
        Write-Log 'installer removed (use -KeepInstaller to keep the downloaded file)'
    }
}

if (!(Test-Path -LiteralPath $envPy)) {
    if ($DryRun) {
        Write-Log "[dry-run] accept Anaconda channel terms and create $EnvName (Python $PythonVersion)"
    } else {
        foreach ($channel in 'main','r','msys2') {
            $null = Invoke-Native $condaExe @('tos','accept','--override-channels','--channel',"https://repo.anaconda.com/pkgs/$channel")
        }
        Write-Log "Creating $EnvName (Python $PythonVersion)"
        $r = Invoke-Native $condaExe @('create','-y','-n',$EnvName,"python=$PythonVersion")
        if ($r.Code -or !(Test-Path -LiteralPath $envPy)) { throw "conda create failed: $($r.Output)" }
    }
}

if ($DryRun) {
    Write-Log '[dry-run] disable base activation and initialize pwsh'
} else {
    $cfg = Invoke-Native $condaExe @('config','--set','auto_activate','false')
    if ($cfg.Code) { $cfg = Invoke-Native $condaExe @('config','--set','auto_activate_base','false') }
    if ($cfg.Code) { throw "conda config failed: $($cfg.Output)" }
}

# Use the static hook only in the PowerShell 7 profile.
$hook = Join-Path $BaseDir 'shell\condabin\conda-hook.ps1'
if (!$DryRun -and !(Test-Path -LiteralPath $hook)) { throw "Missing conda hook: $hook" }
$initBlock = @(
    '#region conda initialize'
    ("& '" + $hook.Replace("'", "''") + "'")
    '#endregion'
)
Set-ProfileBlock $PROFILE.CurrentUserAllHosts '^\s*#region\s+conda\s+initialize' '^\s*#endregion\s*$' $initBlock `
    -AlternateStart '^# >>> conda fast-start >>>' -AlternateEnd '^# <<< conda fast-start <<<'

$block = @(
    "# >>> default conda env: $EnvName >>>"
    ("try { conda activate '" + $EnvName.Replace("'", "''") + "' } catch { }")
    "# <<< default conda env: $EnvName <<<"
)
Set-ProfileBlock $PROFILE.CurrentUserCurrentHost '^# >>> default conda env:' '^# <<< default conda env:' $block

if ($SkipPathUpdate) {
    Write-Log 'User PATH update skipped (-SkipPathUpdate)'
} else {
    Update-UserPath -Prepend @(
        $envDir,
        (Join-Path $envDir 'Scripts'),
        (Join-Path $envDir 'Library\bin'),
        (Join-Path $BaseDir 'condabin')
    )
}

if ($CleanCache) {
    if ($DryRun) {
        Write-Log '[dry-run] would run: conda clean --all -y'
    } else {
        $cl = Invoke-Native $condaExe @('clean', '--all', '-y')
        if ($cl.Code) { throw "conda clean failed: $($cl.Output)" }
    }
}
