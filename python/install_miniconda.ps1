<#
.SYNOPSIS
    One-click installer: Miniconda + a default conda env (default: D:\home\miniconda3 + "tools" / python 3.12).

.DESCRIPTION
    Steps performed (all idempotent - safe to re-run):
      1. Download Miniconda3 installer (curl.exe, resumable) and install silently to -BaseDir
      2. Accept Anaconda channel Terms of Service (required by conda 25+/26.x, non-interactive)
      3. Create conda env -EnvName with -PythonVersion
      4. PowerShell 7 (pwsh): install it with winget ("Microsoft.PowerShell") when it is missing
         (-SkipPwsh turns this off); already installed -> skipped
      5. Make that env the machine default:
           - prepend  <env>, <env>\Scripts, <env>\Library\bin, <base>\condabin  to User PATH (registry, keeps REG_EXPAND_SZ)
           - conda init powershell  (hook -> Documents\WindowsPowerShell\profile.ps1)
           - conda init pwsh        (hook -> Documents\PowerShell\profile.ps1)   [when pwsh is available]
           - append auto-activation block -> Documents\PowerShell\Microsoft.PowerShell_profile.ps1 (pwsh, done first)
             and -> Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1 (Windows PowerShell 5.1)
           - set CurrentUser ExecutionPolicy to RemoteSigned if it would block profiles
           - keep cmd AutoRun clean: a conda hook there would run for EVERY "cmd /c ..." call (incl. tooling)
      6. Optional: conda clean --all (-CleanCache), verify env + PATH + profile

.PARAMETER BaseDir
    Miniconda install root. Must not contain spaces (NSIS /D= limitation).

.PARAMETER EnvName
    Name of the conda env to create and set as default.

.PARAMETER PythonVersion
    Python version spec for the env, e.g. 3.12 or 3.13.

.PARAMETER InstallerUrl
    Miniconda installer URL (override to use a mirror).

.PARAMETER DownloadDir
    Where the installer is cached (default: %TEMP%\miniconda_setup).

.PARAMETER DryRun
    Print what would be done, change nothing.

.PARAMETER CleanCache
    Run "conda clean --all -y" after the env is ready.

.PARAMETER KeepInstaller
    Keep the downloaded installer after installation (default: delete it).

.PARAMETER SkipPathUpdate
    Do not modify the User PATH.

.PARAMETER SkipPwsh
    Do not install PowerShell 7 (pwsh) with winget when it is missing.

.EXAMPLE
    pwsh -ExecutionPolicy Bypass -File D:\home\tools\python\install_miniconda.ps1

.EXAMPLE
    .\install_miniconda.ps1 -BaseDir D:\home\miniconda3 -EnvName tools -PythonVersion 3.12 -CleanCache
#>
[CmdletBinding()]
param(
    [string]$BaseDir = 'D:\home\miniconda3',
    [string]$EnvName = 'tools',
    [string]$PythonVersion = '3.12',
    [string]$InstallerUrl = 'https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe',
    [string]$DownloadDir = (Join-Path $env:TEMP 'miniconda_setup'),
    [switch]$DryRun,
    [switch]$CleanCache,
    [switch]$KeepInstaller,
    [switch]$SkipPathUpdate,
    [switch]$SkipPwsh
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- logging ---
$logDir = Join-Path $PSScriptRoot 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
if ($DryRun) {
    $script:LogFile = Join-Path $logDir 'dryrun.log'
} else {
    $script:LogFile = Join-Path $logDir ('install_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
}

function Write-Log {
    param([string]$Message)
    $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message)
    if (-not $DryRun) { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 }
    Write-Host $Message
}

function Write-LogDetail {
    param([string[]]$Lines)
    foreach ($l in $Lines) {
        $t = [string]$l
        if ($t.Trim() -ne '') {
            if (-not $DryRun) { Add-Content -LiteralPath $script:LogFile -Value ('    ' + $t) -Encoding UTF8 }
        }
    }
}

# Run a native command without letting stderr abort the script (PS 5.1 behaviour).
function Invoke-Native {
    param([string]$FilePath, [string[]]$Arguments)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & $FilePath @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    return [pscustomobject]@{
        Code   = $code
        Output = @($out | ForEach-Object { [string]$_ })
    }
}

# Get the size of a remote file using curl -I (returns $null when unknown).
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

# Download the installer (resume when possible) and validate its size.
function Save-Installer {
    param([string]$Url, [string]$Dest, $ExpectedSize)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $curlArgs = @('-L', '--retry', '5', '--retry-delay', '3', '-s', '-o', $Dest, $Url)
        if (Test-Path -LiteralPath $Dest) {
            $have = (Get-Item -LiteralPath $Dest).Length
            if ($ExpectedSize -and $have -gt 0 -and $have -lt $ExpectedSize) {
                $curlArgs = @('-L', '--retry', '5', '--retry-delay', '3', '-s', '-C', '-', '-o', $Dest, $Url)
            }
        }
        $r = Invoke-Native $curl.Source $curlArgs
        if ($r.Code -ne 0) { Write-Log ("curl exit code = " + $r.Code) }
    } else {
        Write-Log 'curl.exe not found - falling back to Invoke-WebRequest'
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing
    }
    if (-not (Test-Path -LiteralPath $Dest)) { throw "download failed, file not found: $Dest" }
    $got = (Get-Item -LiteralPath $Dest).Length
    if ($ExpectedSize -and $got -ne [int64]$ExpectedSize) { throw "download incomplete: got $got bytes, expected $ExpectedSize bytes" }
    return $got
}

# ------------------------------------------------------- profile / path -----

# Write (or replace) the auto-activation block at the end of a PowerShell profile file.
function Set-ProfileActivation {
    param([string]$Path, [string]$Env)
    $startTag = '# >>> default conda env:'
    $endTag = '# <<< default conda env:'

    $lines = @()
    if (Test-Path -LiteralPath $Path) { $lines = @(Get-Content -LiteralPath $Path -ErrorAction SilentlyContinue) }

    $kept = New-Object System.Collections.Generic.List[string]
    $skipping = $false
    foreach ($l in $lines) {
        if ($l -like ($startTag + '*')) { $skipping = $true; continue }
        if ($l -like ($endTag + '*')) { $skipping = $false; continue }
        if (-not $skipping) { $kept.Add([string]$l) }
    }

    $block = @(
        ($startTag + ' ' + $Env + ' >>>'),
        ('# Auto-activate conda env "' + $Env + '" (conda hook is added above by "conda init")'),
        ('try { conda activate ' + $Env + ' } catch { }'),
        ($endTag + ' ' + $Env + ' <<<')
    )
    if ($kept.Count -gt 0 -and $kept[$kept.Count - 1].Trim() -ne '') { $kept.Add('') }
    foreach ($b in $block) { $kept.Add($b) }

    if ($DryRun) {
        Write-Log ("[dry-run] would write profile: $Path")
        return
    }
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    # Retry + .NET fallback: the very first write into a just-created profile folder can fail
    # with FileNotFoundException (seen on PowerShell 7.7 MSIX right after "conda init pwsh").
    $written = $false
    for ($i = 0; $i -lt 3 -and -not $written; $i++) {
        try { Set-Content -LiteralPath $Path -Value $kept -Encoding UTF8; $written = $true }
        catch { Start-Sleep -Milliseconds 500 }
    }
    if (-not $written) {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllLines($Path, [string[]]$kept, $utf8)
    }
    Write-Log "Profile updated: $Path"
}

function Get-NormalizedPath {
    param([string]$P)
    return $P.Trim().TrimEnd('\').ToLowerInvariant()
}

# Prepend directories to the User PATH stored in the registry (keeps REG_EXPAND_SZ).
function Update-UserPath {
    param([string[]]$Prepend)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    if ($null -eq $key) { throw 'cannot open HKCU\Environment for writing' }

    $raw = $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($null -eq $raw) { $raw = '' }
    $raw = [string]$raw

    $parts = @($raw -split ';' | Where-Object { $_ -and $_.Trim() -ne '' })
    $wantedNorm = @($Prepend | ForEach-Object { Get-NormalizedPath $_ })
    $kept = @($parts | Where-Object { $wantedNorm -notcontains (Get-NormalizedPath $_) })

    $existingHead = @($parts | Select-Object -First $Prepend.Count | ForEach-Object { Get-NormalizedPath $_ })
    $alreadyAtFront = (($existingHead -join '|') -eq ($wantedNorm -join '|'))

    if ($alreadyAtFront -and $kept.Count -eq ($parts.Count - $Prepend.Count)) {
        Write-Log 'User PATH already up to date (skip)'
        $key.Close()
        return
    }

    $newPath = (@($Prepend) + $kept) -join ';'
    if ($DryRun) {
        Write-Log ("[dry-run] would set User PATH = " + $newPath)
        $key.Close()
        return
    }
    $key.SetValue('Path', $newPath, [Microsoft.Win32.RegistryValueKind]::ExpandString)
    $key.Close()
    Write-Log 'User PATH updated (env paths prepended)'

    # Tell Explorer / new processes that the environment changed.
    try {
        if (-not ('Win32.NativeMethods' -as [type])) {
            Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
        }
        $result = [UIntPtr]::Zero
        [void][Win32.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
    } catch {
        Write-Log ('WARN: could not broadcast WM_SETTINGCHANGE: ' + $_.Exception.Message)
    }
}

# PowerShell 7: resolve pwsh from PATH, else from the usual install locations
# (%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe = MSIX / Store app execution alias,
#  %ProgramFiles%\PowerShell\7\pwsh.exe       = MSI install directory).
function Find-Pwsh {
    $cmd = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($c in @(
            (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe'),
            (Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'))) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    return $null
}

# ------------------------------------------------------------------ main ---
function Invoke-Main {
    Write-Log '================ Miniconda one-click setup ================'
    Write-Log ("BaseDir       : " + $BaseDir)
    Write-Log ("EnvName       : " + $EnvName)
    Write-Log ("PythonVersion : " + $PythonVersion)
    Write-Log ("InstallerUrl  : " + $InstallerUrl)
    Write-Log ("DryRun        : " + [bool]$DryRun)

    if (-not [Environment]::Is64BitOperatingSystem) { throw '64-bit Windows is required' }
    if ($BaseDir -match '\s') { throw ("BaseDir must not contain spaces (NSIS /D= limitation): " + $BaseDir) }

    $condaExe = Join-Path $BaseDir 'Scripts\conda.exe'
    $envDir = Join-Path (Join-Path $BaseDir 'envs') $EnvName
    $envPy = Join-Path $envDir 'python.exe'

    # ---- 1. download + silent install ------------------------------------
    if (Test-Path -LiteralPath $condaExe) {
        Write-Log ("Miniconda already installed at " + $BaseDir + " (skip download/install)")
    } elseif ($DryRun) {
        Write-Log ("[dry-run] would download " + $InstallerUrl)
        Write-Log ("[dry-run] would install silently: /InstallationType=JustMe /RegisterPython=0 /AddToPath=0 /S /D=" + $BaseDir)
    } else {
        if (-not (Test-Path -LiteralPath $DownloadDir)) { New-Item -ItemType Directory -Path $DownloadDir -Force | Out-Null }
        $fileName = Split-Path -Leaf ($InstallerUrl -split '\?')[0]
        $exe = Join-Path $DownloadDir $fileName
        $expected = Get-RemoteSize $InstallerUrl
        if ($expected) { Write-Log ("remote installer size: " + $expected + " bytes") } else { Write-Log 'remote installer size: unknown' }

        $needDownload = $true
        if (Test-Path -LiteralPath $exe) {
            $have = (Get-Item -LiteralPath $exe).Length
            if ($expected -and $have -eq $expected) {
                Write-Log ("installer already cached: " + $exe)
                $needDownload = $false
            } else {
                Write-Log ("cached installer incomplete: " + $have + " / " + $expected + " bytes")
            }
        }
        if ($needDownload) {
            Write-Log 'Downloading Miniconda installer ...'
            $got = Save-Installer -Url $InstallerUrl -Dest $exe -ExpectedSize $expected
            Write-Log ("downloaded " + $got + " bytes")
        }

        Write-Log ("Installing Miniconda silently to " + $BaseDir + " ...")
        $argLine = "/InstallationType=JustMe /RegisterPython=0 /AddToPath=0 /S /D=$BaseDir"
        $p = Start-Process -FilePath $exe -ArgumentList $argLine -Wait -PassThru
        Write-Log ("installer exit code = " + $p.ExitCode)
        if (-not (Test-Path -LiteralPath $condaExe)) { throw ("install failed, not found: " + $condaExe) }
        if (-not $KeepInstaller) {
            Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
            Write-Log 'installer removed (use -KeepInstaller to keep the downloaded file)'
        }
    }

    # conda version
    if (Test-Path -LiteralPath $condaExe) {
        $v = Invoke-Native $condaExe @('--version')
        if ($v.Output.Count -gt 0) { Write-Log ("conda: " + ($v.Output | Select-Object -First 1)) }
    } else {
        Write-Log '[dry-run] conda.exe not present yet'
    }

    # ---- 2. Anaconda channel Terms of Service (conda 25+/26.x) -----------
    if ($DryRun) {
        Write-Log '[dry-run] would accept ToS for repo.anaconda.com/pkgs/main, /r, /msys2'
    } else {
        foreach ($ch in @('main', 'r', 'msys2')) {
            $null = Invoke-Native $condaExe @('tos', 'accept', '--override-channels', '--channel', ("https://repo.anaconda.com/pkgs/" + $ch))
        }
        Write-Log 'Anaconda channel ToS accepted (ignored when unsupported by this conda)'
    }

    # ---- 3. create the conda env -----------------------------------------
    if (Test-Path -LiteralPath $envPy) {
        Write-Log ("conda env already exists: " + $envDir)
    } elseif ($DryRun) {
        Write-Log ("[dry-run] would run: conda create -y -n " + $EnvName + " python=" + $PythonVersion)
    } else {
        Write-Log ("Creating conda env '" + $EnvName + "' (python=" + $PythonVersion + ") ...")
        $c = Invoke-Native $condaExe @('create', '-y', '-n', $EnvName, ("python=" + $PythonVersion))
        if ($c.Code -ne 0 -or -not (Test-Path -LiteralPath $envPy)) {
            Write-LogDetail ($c.Output | Select-Object -Last 25)
            throw ("conda create failed (exit " + $c.Code + ")")
        }
        Write-Log ("conda env created: " + $envDir)
    }

    # ---- 4. conda config: never auto-activate base -----------------------
    if ($DryRun) {
        Write-Log '[dry-run] would run: conda config --set auto_activate false'
    } else {
        $cfg = Invoke-Native $condaExe @('config', '--set', 'auto_activate', 'false')
        if ($cfg.Code -ne 0) { $null = Invoke-Native $condaExe @('config', '--set', 'auto_activate_base', 'false') }
        Write-Log 'conda config: auto_activate = false'
    }

    # ---- 4b. PowerShell 7 (pwsh): winget install when missing ------------
    $pwshExe = Find-Pwsh
    if ($pwshExe) {
        Write-Log ('pwsh (PowerShell 7) already installed (skip install): ' + $pwshExe)
    } elseif ($SkipPwsh) {
        Write-Log 'pwsh (PowerShell 7) missing, install skipped (-SkipPwsh)'
    } elseif ($DryRun) {
        Write-Log '[dry-run] would run: winget install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements'
    } else {
        $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
        if (-not $winget) {
            Write-Log 'WARN: pwsh (PowerShell 7) missing and winget.exe not found - install it manually: winget install --id Microsoft.PowerShell'
        } else {
            Write-Log 'pwsh (PowerShell 7) missing - installing with winget ...'
            $wg = Invoke-Native $winget.Source @('install', '--id', 'Microsoft.PowerShell', '--exact', '--source', 'winget', '--silent', '--accept-package-agreements', '--accept-source-agreements')
            Write-LogDetail ($wg.Output | Select-Object -Last 12)
            Write-Log ('winget exit=' + $wg.Code)
            # the installer may have appended PATH entries - pick them up before looking again
            $regPath = @([string][Environment]::GetEnvironmentVariable('Path', 'Machine'), [string][Environment]::GetEnvironmentVariable('Path', 'User'))
            foreach ($seg in (($regPath -join ';') -split ';')) {
                if ($seg -and -not (($env:Path -split ';') -contains $seg)) { $env:Path = $env:Path + ';' + $seg }
            }
            $pwshExe = Find-Pwsh
            if ($pwshExe) { Write-Log ('PowerShell 7 installed: ' + $pwshExe) }
            else { Write-Log 'WARN: PowerShell 7 still not found after winget install - continuing with Windows PowerShell 5.1 only' }
        }
    }
    $hasPwsh = [bool]$pwshExe

    # ---- 5. shell integration --------------------------------------------
    if ($DryRun) {
        Write-Log '[dry-run] would run: conda init powershell'
    } else {
        $init = Invoke-Native $condaExe @('init', 'powershell')
        if ($init.Code -ne 0) { Write-Log ('WARN: conda init powershell exit=' + $init.Code) } else { Write-Log 'conda init powershell done (hook -> Documents\WindowsPowerShell\profile.ps1)' }
    }

    if ($hasPwsh) {
        if ($DryRun) { Write-Log '[dry-run] would run: conda init pwsh' } else {
            $null = Invoke-Native $condaExe @('init', 'pwsh')
            Write-Log 'conda init pwsh done (hook -> Documents\PowerShell\profile.ps1)'
        }
    } else {
        Write-Log 'pwsh (PowerShell 7) not found - only the Windows PowerShell 5.1 profile gets the conda hooks'
    }

    # NEVER leave a conda hook in cmd AutoRun: it would run for EVERY "cmd /c ..." call.
    $cmdKey = 'HKCU:\Software\Microsoft\Command Processor'
    $autorun = (Get-ItemProperty -Path $cmdKey -Name 'AutoRun' -ErrorAction SilentlyContinue).AutoRun
    if ($autorun -and ($autorun -match 'conda')) {
        if ($DryRun) {
            Write-Log ("[dry-run] would remove cmd AutoRun: " + $autorun)
        } else {
            Remove-ItemProperty -Path $cmdKey -Name 'AutoRun' -ErrorAction SilentlyContinue
            Write-Log ("removed cmd AutoRun (it would run conda for every cmd /c): " + $autorun)
        }
    } else {
        Write-Log 'cmd AutoRun is clean (untouched)'
    }

    # ---- 6. execution policy, otherwise profiles are not loaded ----------
    # An effective policy that already allows local scripts (from LocalMachine / Process scope,
    # e.g. PowerShell 7 MSIX where a CurrentUser powershell.config.json may not exist yet) is
    # enough; only when it does not, try to set the CurrentUser scope.
    $pol = Get-ExecutionPolicy -Scope CurrentUser
    $eff = Get-ExecutionPolicy
    if (@('RemoteSigned', 'Unrestricted', 'Bypass') -contains $eff) {
        Write-Log ("ExecutionPolicy allows profiles: effective " + $eff + " (CurrentUser scope: " + $pol + ")")
    } elseif (@('Undefined', 'Restricted', 'AllSigned') -contains $pol) {
        if ($DryRun) {
            Write-Log ("[dry-run] would set CurrentUser ExecutionPolicy to RemoteSigned (now " + $pol + ")")
        } else {
            try { Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force -ErrorAction Stop }
            catch { Write-Log ('WARN: Set-ExecutionPolicy: ' + $_.Exception.Message) }
            Write-Log ("ExecutionPolicy(CurrentUser) = " + (Get-ExecutionPolicy -Scope CurrentUser) + ", effective " + (Get-ExecutionPolicy))
        }
    } else {
        Write-Log ("ExecutionPolicy(CurrentUser) already " + $pol)
    }

    # ---- 7. PowerShell profile auto-activation (pwsh 7 first) ------------
    $profiles = @()
    if ($hasPwsh) { $profiles += (Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1') }
    $profiles += (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1')
    foreach ($pf in $profiles) { Set-ProfileActivation -Path $pf -Env $EnvName }

    # ---- 8. User PATH: env first so "python" always resolves to the env ---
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

    # ---- 9. optional package cache cleanup --------------------------------
    if ($CleanCache) {
        if ($DryRun) {
            Write-Log '[dry-run] would run: conda clean --all -y'
        } else {
            $cl = Invoke-Native $condaExe @('clean', '--all', '-y')
            Write-Log ('conda clean --all exit=' + $cl.Code)
        }
    }

    # ---- 10. verification -------------------------------------------------
    Write-Log '-------------------- verification --------------------'
    if ($DryRun) {
        Write-Log '[dry-run] verification skipped'
        Write-Log '================ dry-run finished ================'
        return
    }
    if (-not (Test-Path -LiteralPath $envPy)) { throw ("verification failed, missing: " + $envPy) }
    $pv = Invoke-Native $envPy @('-V')
    Write-Log ("env python : " + ($pv.Output -join ' '))
    $pipv = Invoke-Native $envPy @('-m', 'pip', '--version')
    Write-Log ("env pip    : " + ($pipv.Output -join ' '))
    if ($hasPwsh) {
        $pw = Invoke-Native $pwshExe @('-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()')
        $pwVer = @($pw.Output | Where-Object { $_ -match '^\d+\.\d+' } | Select-Object -First 1)
        Write-Log ("pwsh       : " + $pwshExe + " -> " + ($pwVer -join ''))
    } else {
        Write-Log 'pwsh       : (not installed)'
    }

    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $inPath = $false
    if ($userPath) {
        $norm = @($userPath -split ';' | Where-Object { $_ } | ForEach-Object { Get-NormalizedPath $_ })
        $inPath = ($norm -contains (Get-NormalizedPath $envDir))
    }
    Write-Log ("User PATH contains env dir: " + $(if ($inPath) { 'OK' } else { 'MISSING' }))

    foreach ($pf in $profiles) {
        $ok = $false
        if (Test-Path -LiteralPath $pf) { $ok = [bool](Select-String -LiteralPath $pf -Pattern ('conda activate ' + $EnvName) -SimpleMatch -Quiet) }
        Write-Log ("profile auto-activate " + $pf + " : " + $(if ($ok) { 'OK' } else { 'MISSING' }))
    }
    Write-Log '====================================================='
    Write-Log ("Done. Open a NEW terminal to pick up the changes (default conda env: " + $EnvName + ").")
}

# ------------------------------------------------------------------ run ----
try {
    Invoke-Main
    Write-Host ''
    Write-Host 'SUCCESS'
    if (-not $DryRun) { Write-Host ("log: " + $script:LogFile) }
    exit 0
} catch {
    Write-Host ''
    Write-Host ("ERROR: " + $_.Exception.Message)
    if (-not $DryRun) { Write-Host ("log: " + $script:LogFile) }
    exit 1
}

