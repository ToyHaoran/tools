<#
.SYNOPSIS
    One-click installer: psmux (native tmux for Windows) -> -InstallDir + User PATH.

.DESCRIPTION
    psmux is a native Windows terminal multiplexer (Rust + ConPTY) that speaks the tmux command
    language and ships three binaries: psmux.exe, pmux.exe and tmux.exe. Sessions live in a
    background server process, so closing the terminal only detaches - the task keeps running and
    "tmux attach" brings the live output (and its scrollback) back.

    Steps performed (all idempotent - safe to re-run):
      1. Resolve the release to install: "latest" via the GitHub API, or an explicit -Version
      2. Download psmux-v<ver>-windows-<arch>.zip with curl.exe (resumable, via -Proxy or the
         Windows system proxy) and verify it: size from the API, SHA256 from a built-in table
      3. Extract psmux.exe / pmux.exe / tmux.exe (+ README.md, LICENSE) to -InstallDir
      4. Prepend -InstallDir to the User PATH (registry, keeps REG_EXPAND_SZ, broadcast WM_SETTINGCHANGE)
      5. Optional -InitConfig: write a starter %USERPROFILE%\.psmux.conf when no psmux/tmux config exists
      6. Verify: psmux -V / tmux -V, then a real detach/attach smoke test
         (new-session -d -> send-keys -> capture-pane -> kill-session)

.PARAMETER InstallDir
    Install directory (default: D:\home\psmux).

.PARAMETER Version
    Release to install: "latest" (default) or a version such as 3.4.0 (leading "v" optional).

.PARAMETER DownloadDir
    Where the release zip is cached (default: %TEMP%\psmux_setup).

.PARAMETER Proxy
    HTTP proxy for GitHub downloads, e.g. http://127.0.0.1:7897. Default: the Windows (WinINET)
    system proxy when one is enabled, otherwise direct. -NoProxy forces a direct connection.

.PARAMETER DryRun
    Print what would be done, change nothing.

.PARAMETER KeepZip
    Keep the downloaded zip after installation (default: delete it).

.PARAMETER SkipPathUpdate
    Do not modify the User PATH.

.PARAMETER InitConfig
    Write a starter %USERPROFILE%\.psmux.conf (only when no psmux/tmux config file exists yet).

.PARAMETER SkipVerify
    Skip the detach/attach smoke test (the version check still runs).

.EXAMPLE
    pwsh -ExecutionPolicy Bypass -File D:\home\tools\python\install_tmux.ps1

.EXAMPLE
    .\install_tmux.ps1 -DryRun

.EXAMPLE
    .\install_tmux.ps1 -Version 3.4.0 -Proxy http://127.0.0.1:7897 -InitConfig
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'D:\home\psmux',
    [string]$Version = 'latest',
    [string]$DownloadDir = (Join-Path $env:TEMP 'psmux_setup'),
    [string]$Proxy = '',
    [switch]$NoProxy,
    [switch]$DryRun,
    [switch]$KeepZip,
    [switch]$SkipPathUpdate,
    [switch]$InitConfig,
    [switch]$SkipVerify
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:Repo = 'psmux/psmux'
$script:ApiBase = 'https://api.github.com/repos/' + $script:Repo

# SHA256 of release zips already verified (from the winget manifest / this script): "<ver>|<arch>".
$script:KnownSha256 = @{
    '3.4.0|x64' = 'a66b6be7c13c6fa0dc3660a267b9e34eaa91a4eb7f07fbd55a0468018bd0f721'
}

# ---------------------------------------------------------------- logging ---
$logDir = Join-Path $PSScriptRoot 'logs'
if ($DryRun) {
    $script:LogFile = $null
} else {
    if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $script:LogFile = Join-Path $logDir ('tmux_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
}



function Write-Log {
    param([string]$Message)
    if ($script:LogFile) {
        $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message)
        Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
    }
    Write-Host $Message
}

function Write-LogDetail {
    param([string[]]$Lines)
    foreach ($l in $Lines) {
        $t = [string]$l
        if ($t.Trim() -ne '' -and $script:LogFile) {
            Add-Content -LiteralPath $script:LogFile -Value ('    ' + $t) -Encoding UTF8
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

# -------------------------------------------------------------- networking ---

# HTTP proxy for GitHub: -Proxy, else the Windows (WinINET) system proxy, else direct (-NoProxy = direct).
function Resolve-Proxy {
    if ($NoProxy) { return $null }
    if ($Proxy) {
        if ($Proxy -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { return $Proxy }
        return ('http://' + $Proxy)
    }
    try {
        $ie = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
    } catch {
        return $null
    }
    if (-not $ie.ProxyEnable -or -not $ie.ProxyServer) { return $null }
    $server = [string]$ie.ProxyServer
    if ($server -match '=') {
        # per-protocol form: "http=host:port;https=host:port;..."
        $map = @{}
        foreach ($kv in ($server -split ';')) {
            $p = $kv -split '=', 2
            if ($p.Count -eq 2) { $map[$p[0].Trim().ToLowerInvariant()] = $p[1].Trim() }
        }
        if ($map.ContainsKey('https')) { $server = $map['https'] }
        elseif ($map.ContainsKey('http')) { $server = $map['http'] }
        else { return $null }
    }
    if ($server -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { return $server }
    return ('http://' + $server)
}

# curl.exe with -sS + the resolved proxy; returns $null when curl.exe is unavailable.
function Invoke-Curl {
    param([string[]]$CurlArgs)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) { return $null }
    $all = @('-sS')
    if ($script:ProxyUrl) { $all += @('--proxy', $script:ProxyUrl) }
    $all += $CurlArgs
    return Invoke-Native $curl.Source $all
}

# Release metadata from the GitHub API: version, tag, asset list (name/size/url).
function Get-ReleaseInfo {
    param([string]$VersionSpec)
    if ($VersionSpec -and ($VersionSpec -ne 'latest')) {
        $tag = 'v' + ($VersionSpec -replace '^[vV]', '')
        $url = $script:ApiBase + '/releases/tags/' + $tag
    } else {
        $url = $script:ApiBase + '/releases/latest'
    }
    $r = Invoke-Curl @('-L', '--max-time', '60', '-H', 'Accept: application/vnd.github+json', '-H', 'User-Agent: psmux-install-script', $url)
    if ($null -eq $r) { throw 'curl.exe not found; cannot query the GitHub API' }
    if ($r.Code -ne 0) {
        $last = @($r.Output | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 1)
        throw ('GitHub API request failed (curl exit ' + $r.Code + '): ' + ($last -join ' '))
    }
    $json = ($r.Output -join "`n")
    try { $rel = $json | ConvertFrom-Json }
    catch { throw ('GitHub API returned unexpected content: ' + $json.Substring(0, [Math]::Min(160, $json.Length))) }
    if (-not $rel.tag_name) { throw ('release not found: ' + $VersionSpec) }
    $assets = @()
    foreach ($a in @($rel.assets)) {
        $assets += [pscustomobject]@{ Name = [string]$a.name; Size = [int64]$a.size; Url = [string]$a.browser_download_url }
    }
    # PowerShell 7 turns the ISO date into a [datetime]; Windows PowerShell 5.1 keeps the string
    $pub = $rel.published_at
    if ($pub -is [datetime]) {
        $pubText = $pub.ToString('yyyy-MM-dd')
    } else {
        $pubText = [string]$pub
        $pubText = $pubText.Substring(0, [Math]::Min(10, $pubText.Length))
    }
    return [pscustomobject]@{
        Version     = ([string]$rel.tag_name -replace '^[vV]', '')
        Tag         = [string]$rel.tag_name
        PublishedAt = $pubText
        Assets      = $assets
    }
}

# CPU architecture as used in the release asset names: x64 / arm64 / x86.
function Get-Arch {
    $raw = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $raw = $env:PROCESSOR_ARCHITEW6432 }
    switch -Regex ($raw) {
        '^(AMD64|X64)$' { return 'x64' }
        '^ARM64$'       { return 'arm64' }
        '^X86$'         { return 'x86' }
        default         { throw ('unsupported processor architecture: ' + $raw) }
    }
}

# Download the release zip (resume when possible) and validate its size.
function Save-Zip {
    param([string]$Url, [string]$Dest, [int64]$ExpectedSize = 0)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $a = @('-L', '--retry', '5', '--retry-delay', '3', '--max-time', '900')
        if (Test-Path -LiteralPath $Dest) {
            $have = (Get-Item -LiteralPath $Dest).Length
            if ($ExpectedSize -gt 0 -and $have -gt 0 -and $have -lt $ExpectedSize) { $a += @('-C', '-') }
        }
        $a += @('-o', $Dest, $Url)
        $r = Invoke-Curl $a
        if ($r.Code -ne 0) {
            $last = @($r.Output | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 1)
            Write-Log ('curl exit code = ' + $r.Code + ' ' + ($last -join ' '))
        }
    } else {
        Write-Log 'curl.exe not found - falling back to Invoke-WebRequest'
        if ($script:ProxyUrl) {
            Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing -Proxy $script:ProxyUrl
        } else {
            Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing
        }
    }
    if (-not (Test-Path -LiteralPath $Dest)) { throw ('download failed, file not found: ' + $Dest) }
    $got = (Get-Item -LiteralPath $Dest).Length
    if ($ExpectedSize -gt 0 -and $got -ne $ExpectedSize) {
        throw ('download incomplete: got ' + $got + ' bytes, expected ' + $ExpectedSize + ' bytes (re-run to resume)')
    }
    return $got
}

# Version reported by an installed psmux.exe ("psmux 3.4.0 (hash date)"), or $null.
function Get-InstalledVersion {
    param([string]$Exe)
    if (-not (Test-Path -LiteralPath $Exe)) { return $null }
    $r = Invoke-Native $Exe @('-V')
    foreach ($l in $r.Output) {
        if ([string]$l -match '^psmux\s+(\S+)') { return $Matches[1] }
    }
    return $null
}



# ------------------------------------------------------- profile / path -----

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
        Write-Log ('[dry-run] would set User PATH = ' + $newPath)
        $key.Close()
        return
    }
    $key.SetValue('Path', $newPath, [Microsoft.Win32.RegistryValueKind]::ExpandString)
    $key.Close()
    Write-Log ('User PATH updated (prepended: ' + ($Prepend -join ', ') + ')')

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

# Write a starter %USERPROFILE%\.psmux.conf, but only when no psmux/tmux config exists yet
# (psmux reads the FIRST of: ~/.psmux.conf, ~/.psmuxrc, ~/.tmux.conf, ~/.config/psmux/psmux.conf).
function Write-StarterConfig {
    $homeDir = $env:USERPROFILE
    $candidates = @(
        (Join-Path $homeDir '.psmux.conf'),
        (Join-Path $homeDir '.psmuxrc'),
        (Join-Path $homeDir '.tmux.conf'),
        (Join-Path (Join-Path $homeDir '.config\psmux') 'psmux.conf')
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) {
            Write-Log ('config already present, left untouched: ' + $c)
            return
        }
    }

    $dest = Join-Path $homeDir '.psmux.conf'
    $lines = @(
        '# ~/.psmux.conf - starter config written by install_tmux.ps1 (tmux-compatible syntax)',
        '# psmux reads the first of: ~/.psmux.conf, ~/.psmuxrc, ~/.tmux.conf, ~/.config/psmux/psmux.conf',
        '',
        '# mouse: wheel scrolls into copy mode, click focuses a pane, drag resizes pane borders',
        'set -g mouse on',
        '',
        '# scrollback kept per pane (psmux default: 2000)',
        'set -g history-limit 50000',
        '',
        '# window / pane numbering',
        'set -g base-index 1',
        'set -g pane-base-index 1',
        'set -g renumber-windows on',
        '',
        '# warm pool: psmux pre-spawns spare shells so new-session / new-window feel instant.',
        '# Each spare is a real shell (~100 MB working set); 0 disables the pool (cold start).',
        '# set -g warm-pool-size 0',
        '',
        '# status bar',
        "set -g status-left '[#S] '",
        "set -g status-right '%H:%M %d-%b'",
        '',
        '# Prefix + r reloads this file',
        "bind r source-file ~/.psmux.conf \; display-message 'psmux.conf reloaded'",
        ''
    )
    if ($DryRun) {
        Write-Log ('[dry-run] would write starter config: ' + $dest)
        return
    }
    Set-Content -LiteralPath $dest -Value $lines -Encoding UTF8
    Write-Log ('starter config written: ' + $dest)
}

# Prove the thing you actually install psmux for: a session that lives in a background server and
# whose live output can be read back from outside (new-session -d -> send-keys -> capture-pane).
function Invoke-SmokeTest {
    param([string]$Exe)
    $sess = 'psmux_selftest'
    $marker = 'psmux_smoke_ok'

    # a leftover session from an aborted run would skew the test
    $null = Invoke-Native $Exe @('kill-session', '-t', $sess)

    $r = Invoke-Native $Exe @('new-session', '-d', '-s', $sess)
    if ($r.Code -ne 0) {
        Write-LogDetail $r.Output
        throw ('smoke test: new-session failed (exit ' + $r.Code + ')')
    }

    # the session must show up in "psmux ls" (same lookup "attach -t <name>" does)
    $listed = $false
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        $ls = Invoke-Native $Exe @('ls')
        if (($ls.Output -join "`n") -match [regex]::Escape($sess + ':')) { $listed = $true; break }
    }
    if (-not $listed) { throw 'smoke test: session did not appear in "psmux ls"' }
    Write-Log 'smoke test: detached session created (new-session -d) and listed by "ls"'

    # wait for the pane shell prompt before typing into it (conda profile may take a moment)
    for ($i = 0; $i -lt 30; $i++) {
        $cap = Invoke-Native $Exe @('capture-pane', '-t', $sess, '-p')
        if (@($cap.Output | Where-Object { $_ -match 'PS .*>' }).Count -gt 0) { break }
        Start-Sleep -Milliseconds 500
    }

    # type a command into the pane from outside, as a script would
    $sk = Invoke-Native $Exe @('send-keys', '-t', $sess, ('Write-Output ' + $marker), 'Enter')
    if ($sk.Code -ne 0) {
        Write-LogDetail $sk.Output
        throw ('smoke test: send-keys failed (exit ' + $sk.Code + ')')
    }

    # the marker must appear as its own output line (not the echoed input line)
    $seen = $false
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        $cap = Invoke-Native $Exe @('capture-pane', '-t', $sess, '-p')
        if (@($cap.Output | Where-Object { ([string]$_).Trim() -eq $marker }).Count -gt 0) { $seen = $true; break }
    }
    if (-not $seen) { throw 'smoke test: command output never showed up in capture-pane' }
    Write-Log 'smoke test: send-keys + capture-pane round trip OK (the "attach and read the log" path)'

    # options loaded from the config file of this session are visible from outside
    $opt = Invoke-Native $Exe @('show-options', '-g', 'history-limit')
    if ($opt.Code -eq 0 -and $opt.Output.Count -gt 0) {
        Write-Log ('smoke test: ' + (@($opt.Output) -join ' '))
    }

    $null = Invoke-Native $Exe @('kill-session', '-t', $sess)
    Write-Log 'smoke test: session killed (kill-session)'
}

# ------------------------------------------------------------------ main ---
function Invoke-Main {
    Write-Log '================ psmux (tmux for Windows) setup ================'
    Write-Log ('InstallDir   : ' + $InstallDir)
    Write-Log ('Version      : ' + $Version)
    Write-Log ('DownloadDir  : ' + $DownloadDir)
    Write-Log ('DryRun       : ' + [bool]$DryRun)

    $arch = Get-Arch
    $script:ProxyUrl = Resolve-Proxy
    if ($script:ProxyUrl) { Write-Log ('Proxy        : ' + $script:ProxyUrl) } else { Write-Log 'Proxy        : (direct)' }
    Write-Log ('Arch         : ' + $arch)

    $psmuxExe = Join-Path $InstallDir 'psmux.exe'
    $installed = Get-InstalledVersion $psmuxExe
    if ($installed) { Write-Log ('installed    : psmux ' + $installed + ' (' + $InstallDir + ')') }
    else { Write-Log 'installed    : (none)' }

    # ---- 1. resolve the release -------------------------------------------
    $rel = $null
    try {
        $rel = Get-ReleaseInfo -VersionSpec $Version
        Write-Log ('release      : ' + $rel.Tag + ' (published ' + $rel.PublishedAt + ')')
    } catch {
        $msg = $_.Exception.Message
        if ($DryRun) { Write-Log ('[dry-run] could not resolve release: ' + $msg) }
        elseif ($Version -eq 'latest') { throw ('cannot resolve the latest release: ' + $msg + '. Re-run with -Version <x.y.z> (e.g. -Version 3.4.0) or -Proxy <url>.') }
        else { Write-Log ('WARN: GitHub API not reachable (' + $msg + ') - using the direct download URL') }
    }

    $targetVer = $null
    if ($rel) { $targetVer = $rel.Version }
    elseif ($Version -and ($Version -ne 'latest')) { $targetVer = ($Version -replace '^[vV]', '') }

    if (-not $targetVer) {
        if ($DryRun) {
            Write-Log '[dry-run] target version unknown (GitHub API unreachable) - nothing else to plan'
            Write-Log '================ dry-run finished ================'
            return
        }
        if (-not $installed) { throw 'cannot resolve the release to install (GitHub API unreachable). Re-run with -Version <x.y.z> or fix the proxy.' }
        Write-Log ('WARN: could not resolve a target release; keeping installed psmux ' + $installed)
    }

    $assetName = ''
    $assetUrl = ''
    $assetSize = [int64]0
    $zip = ''
    $knownSha = $null
    if ($targetVer) {
        $assetName = 'psmux-v' + $targetVer + '-windows-' + $arch + '.zip'
        $assetUrl = 'https://github.com/' + $script:Repo + '/releases/download/v' + $targetVer + '/' + $assetName
        if ($rel) {
            $match = @($rel.Assets | Where-Object { $_.Name -eq $assetName })
            if ($match.Count -eq 0) {
                throw ('release v' + $targetVer + ' has no asset ' + $assetName + ' (available: ' + (@($rel.Assets | ForEach-Object { $_.Name }) -join ', ') + ')')
            }
            $assetUrl = $match[0].Url
            $assetSize = [int64]$match[0].Size
        }
        $zip = Join-Path $DownloadDir $assetName
        $knownSha = $script:KnownSha256[($targetVer + '|' + $arch)]
    }

    if ($DryRun) {
        if ($targetVer) {
            $sizeText = 'size unknown'
            if ($assetSize -gt 0) { $sizeText = [string]$assetSize + ' bytes' }
            Write-Log ('[dry-run] target asset: ' + $assetName + ' (' + $sizeText + ')')
            Write-Log ('[dry-run] would download ' + $assetUrl)
            if ($knownSha) { Write-Log ('[dry-run] would verify size + SHA256 ' + $knownSha) }
            else { Write-Log '[dry-run] would verify size (no reference SHA256 for this version/arch in the script)' }
            Write-Log ('[dry-run] would extract psmux.exe, pmux.exe, tmux.exe (+ README.md, LICENSE) to ' + $InstallDir)
        }
        if ($SkipPathUpdate) { Write-Log '[dry-run] User PATH would be left alone (-SkipPathUpdate)' }
        else { Write-Log ('[dry-run] would prepend ' + $InstallDir + ' to the User PATH (HKCU\Environment\Path)') }
        if ($InitConfig) { Write-StarterConfig } else { Write-Log '[dry-run] starter config not written (use -InitConfig)' }
        if ($SkipVerify) { Write-Log '[dry-run] smoke test skipped (-SkipVerify)' }
        else { Write-Log '[dry-run] would run: psmux -V, tmux -V, then new-session -d -> send-keys -> capture-pane -> kill-session' }
        Write-Log '================ dry-run finished ================'
        return
    }

    # ---- 2. download + extract -------------------------------------------
    if ($targetVer -and -not ($installed -and ($installed -eq $targetVer))) {
        # Never overwrite binaries that are in use. psmux keeps an idle "warm" server around
        # (pre-spawned spares, no sessions) - that one is safe to stop. Real sessions are not:
        # abort and let the user decide.
        $running = @(Get-Process -Name 'psmux', 'pmux', 'tmux' -ErrorAction SilentlyContinue)
        if ($running.Count -gt 0) {
            # ask an installed psmux.exe (this install dir, else the running image) for the session list
            $probe = $null
            if (Test-Path -LiteralPath $psmuxExe) { $probe = $psmuxExe }
            else {
                foreach ($proc in $running) {
                    $pp = $null
                    try { $pp = [string]$proc.Path } catch { }
                    if ($pp -and (Test-Path -LiteralPath $pp)) { $probe = $pp; break }
                }
            }
            $sessions = -1
            if ($probe) {
                $ls = Invoke-Native $probe @('ls')
                $sessions = @($ls.Output | Where-Object { $_ -match ':\s+\d+\s+windows' }).Count
            }
            if ($sessions -ne 0) {
                $pids = @($running | ForEach-Object { $_.ProcessName + ':' + $_.Id })
                throw ('psmux sessions are still running (' + ($pids -join ', ') + '). Close them and run "psmux kill-server", then re-run.')
            }
            foreach ($proc in $running) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
            Start-Sleep -Milliseconds 500
            Write-Log ('stopped ' + $running.Count + ' idle warm psmux process(es) (no sessions were running)')
        }
        if (-not (Test-Path -LiteralPath $DownloadDir)) { New-Item -ItemType Directory -Path $DownloadDir -Force | Out-Null }

        $needDownload = $true
        if (Test-Path -LiteralPath $zip) {
            $have = (Get-Item -LiteralPath $zip).Length
            $sizeOk = ($assetSize -eq 0 -or $have -eq $assetSize)
            $hashOk = $true
            if ($knownSha) { $hashOk = ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -eq $knownSha) }
            if ($sizeOk -and $hashOk) {
                Write-Log ('zip already cached: ' + $zip)
                $needDownload = $false
            } else {
                Write-Log ('cached zip is incomplete or stale (' + $have + ' bytes, expected ' + $assetSize + ')')
            }
        }
        if ($needDownload) {
            Write-Log ('downloading ' + $assetUrl)
            $got = Save-Zip -Url $assetUrl -Dest $zip -ExpectedSize $assetSize
            Write-Log ('downloaded ' + $got + ' bytes')
        }

        $sha = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
        if ($knownSha) {
            if ($sha -ne $knownSha) { throw ('SHA256 mismatch: got ' + $sha + ', expected ' + $knownSha) }
            Write-Log ('SHA256 OK: ' + $sha)
        } else {
            Write-Log ('SHA256: ' + $sha + ' (no reference hash for v' + $targetVer + ' ' + $arch + ' in this script)')
        }

        # extract to a staging dir first, then copy the binaries into place
        $stage = Join-Path $DownloadDir 'extract'
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
        if (-not (Test-Path -LiteralPath (Join-Path $stage 'psmux.exe'))) { throw ('unexpected zip layout: psmux.exe not found in ' + $stage) }
        if (-not (Test-Path -LiteralPath $InstallDir)) { New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null }
        foreach ($f in @('psmux.exe', 'pmux.exe', 'tmux.exe', 'README.md', 'LICENSE')) {
            $src = Join-Path $stage $f
            if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $InstallDir $f) -Force }
        }
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log ('installed psmux ' + $targetVer + ' to ' + $InstallDir + ' (psmux.exe, pmux.exe, tmux.exe)')
        if (-not $KeepZip) {
            Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
            Write-Log 'zip removed (use -KeepZip to keep the download)'
        }
    } elseif ($installed) {
        Write-Log ('psmux ' + $installed + ' already installed at ' + $InstallDir + ' (skip download/extract)')
    }

    # ---- 3. User PATH ----------------------------------------------------
    if ($SkipPathUpdate) { Write-Log 'User PATH update skipped (-SkipPathUpdate)' }
    else { Update-UserPath -Prepend @($InstallDir) }

    # ---- 4. optional starter config --------------------------------------
    if ($InitConfig) { Write-StarterConfig }
    else { Write-Log 'starter config skipped (use -InitConfig to write ~/.psmux.conf)' }

    # ---- 5. verification -------------------------------------------------
    Write-Log '-------------------- verification --------------------'
    $installed = Get-InstalledVersion $psmuxExe
    if (-not $installed) { throw ('verification failed: "' + $psmuxExe + ' -V" printed no version') }
    Write-Log ('psmux -V  : ' + $installed)
    $tv = Invoke-Native (Join-Path $InstallDir 'tmux.exe') @('-V')
    Write-Log ('tmux -V   : ' + (@($tv.Output | Where-Object { $_.Trim() -ne '' }) -join ' | '))

    # make the new install usable in this session too (new terminals get it from the User PATH)
    $sessionPath = @($env:Path -split ';' | ForEach-Object { Get-NormalizedPath $_ })
    if ($sessionPath -notcontains (Get-NormalizedPath $InstallDir)) { $env:Path = $InstallDir + ';' + $env:Path }

    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $inPath = $false
    if ($userPath) {
        $norm = @($userPath -split ';' | Where-Object { $_ } | ForEach-Object { Get-NormalizedPath $_ })
        $inPath = ($norm -contains (Get-NormalizedPath $InstallDir))
    }
    Write-Log ('User PATH contains install dir: ' + $(if ($inPath) { 'OK' } else { 'MISSING' }))

    if (Get-Command pwsh -ErrorAction SilentlyContinue) {
        Write-Log 'pane shell: PowerShell 7 (pwsh) found'
    } else {
        Write-Log 'WARN: pwsh (PowerShell 7) not found - panes fall back to Windows PowerShell 5.1'
        Write-Log '      recommended: winget install --id Microsoft.PowerShell'
    }

    $conf = $null
    foreach ($c in @('.psmux.conf', '.psmuxrc', '.tmux.conf', '.config\psmux\psmux.conf')) {
        $p = Join-Path $env:USERPROFILE $c
        if (Test-Path -LiteralPath $p) { $conf = $p; break }
    }
    if ($conf) { Write-Log ('config in use: ' + $conf) } else { Write-Log 'config in use: (none)' }

    if ($SkipVerify) { Write-Log 'smoke test skipped (-SkipVerify)' }
    else { Invoke-SmokeTest -Exe $psmuxExe }

    Write-Log '====================================================='
    Write-Log 'Done. Open a NEW terminal (PATH is already updated), then:'
    Write-Log '  tmux new -s work        start a named session and run your task inside it'
    Write-Log '  Ctrl-b d                detach - the task keeps running in the background'
    Write-Log '  tmux ls                 list sessions'
    Write-Log '  tmux attach -t work     come back and watch the live output / scrollback'
}

# ------------------------------------------------------------------ run ----
try {
    Invoke-Main
    Write-Host ''
    Write-Host 'SUCCESS'
    if (-not $DryRun) { Write-Host ('log: ' + $script:LogFile) }
    exit 0
} catch {
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message)
    if (-not $DryRun) { Write-Host ('log: ' + $script:LogFile) }
    exit 1
}



