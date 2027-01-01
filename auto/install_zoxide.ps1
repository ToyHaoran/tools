#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$InstallDir = 'D:\home\zoxide',
    [string]$Version = 'latest',
    [string]$DownloadDir = (Join-Path $env:TEMP 'zoxide_setup'),
    [string]$Proxy = '',
    [switch]$NoProxy,
    [switch]$DryRun,
    [switch]$KeepZip,
    [switch]$SkipPathUpdate,
    [switch]$SkipProfile,
    [string]$Cmd = ''
)

$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot\modules\Installer.psm1"
Initialize-Installer -Name zoxide -DryRun:$DryRun


$arch = Get-Arch
$assetArch = switch ($arch) {
    x64 { 'x86_64' }
    arm64 { 'aarch64' }
    default { throw "Unsupported zoxide architecture: $arch" }
}
$package = @{
    Repo = 'ajeetdsouza/zoxide'
    Executables = 'zoxide.exe'
    VersionFlag = '--version'
    AssetTemplate = "zoxide-{0}-$assetArch-pc-windows-msvc.zip"
    KnownHashes = @{
        '0.11.0|x64'   = 'cfc6e70f4daa794502023f90eb810756e678e90c7c98d8b95e55c26daa25c6e8'
        '0.11.0|arm64' = '210038c6290280dacb5c7bc2d35a1da2dc22a2fc3d315b9f61e3cb2331fafd37'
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

if (!$SkipProfile) {
    $initArgs = 'powershell'
    if ($Cmd) { $initArgs += " --cmd '" + $Cmd.Replace("'", "''") + "'" }
    $dir = $InstallDir.Replace("'", "''")
    $block = @(
        '# >>> zoxide init >>>'
        "if (!(Get-Command zoxide -ErrorAction SilentlyContinue)) { `$env:Path = '$dir;' + `$env:Path }"
        "Invoke-Expression (zoxide init $initArgs | Out-String)"
        '# <<< zoxide init <<<'
    )
    Set-ProfileBlock $PROFILE.CurrentUserCurrentHost '^# >>> zoxide init >>>' '^# <<< zoxide init <<<' $block
}
