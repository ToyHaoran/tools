#Requires -Version 7.0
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
    [switch]$SkipVerify # Legacy option, no automatic session test
)

$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot\modules\Installer.psm1"
Initialize-Installer -Name tmux -DryRun:$DryRun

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

}

$arch = Get-Arch
$package = @{
    Repo = 'psmux/psmux'
    Executables = 'psmux.exe','pmux.exe','tmux.exe'
    VersionFlag = '-V'
    AssetTemplate = "psmux-v{0}-windows-$arch.zip"
    KnownHashes = @{
        '3.4.0|x64' = 'a66b6be7c13c6fa0dc3660a267b9e34eaa91a4eb7f07fbd55a0468018bd0f721'
    }
    Version = $Version
    Arch = $arch
    InstallDir = $InstallDir
    DownloadDir = $DownloadDir
    Proxy = $Proxy
    NoProxy = $NoProxy
    KeepZip = $KeepZip
}
Install-Release @package
if (!$SkipPathUpdate) { Update-UserPath -Prepend $InstallDir }
if ($InitConfig) { Write-StarterConfig }
