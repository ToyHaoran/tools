$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Environment.ps1"
. "$PSScriptRoot\Downloads.ps1"

function Initialize-Installer {
    param([string]$Name, [switch]$DryRun)
    $script:Preview = $DryRun
    $script:LogFile = $null
    if ($DryRun) { return }
    $dir = Join-Path $PSScriptRoot '..\logs'
    [void][IO.Directory]::CreateDirectory($dir)
    $script:LogFile = Join-Path $dir "$Name-$(Get-Date -Format yyyyMMdd_HHmmss).log"
    Write-Host "Log: $script:LogFile"
}

function Write-Log {
    param([string]$Message)
    if ($script:LogFile) {
        Add-Content -LiteralPath $script:LogFile -Value "[$(Get-Date -Format HH:mm:ss)] $Message"
    }
    Write-Host $Message
}

function Invoke-Native {
    param([string]$FilePath, [string[]]$Arguments)
    $PSNativeCommandUseErrorActionPreference = $false
    $output = & $FilePath @Arguments 2>&1
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = [string[]]@($output) }
}

Export-ModuleMember -Function Initialize-Installer, Write-Log, Invoke-Native, Update-UserPath,
    Set-ProfileBlock, Install-Release, Save-Download, Get-Arch
