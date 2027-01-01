function Set-ProfileBlock {
    param([string]$Path, [string]$Start, [string]$End, [string[]]$Block, [string]$AlternateStart, [string]$AlternateEnd)
    $original = @()
    if (Test-Path -LiteralPath $Path) { $original = @(Get-Content -LiteralPath $Path) }
    $closing = $null
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($line in $original) {
        if (!$closing) {
            if ($line -match $Start) { $closing = $End }
            elseif ($AlternateStart -and $line -match $AlternateStart) { $closing = $AlternateEnd }
            else { $lines.Add($line) }
        } elseif ($line -match $closing) { $closing = $null }
    }
    if ($closing) { throw "Unclosed profile block in $Path (expected $closing)" }
    if (!$Block -and $lines.Count -eq $original.Count) { return }
    while ($lines.Count -and !$lines[-1].Trim()) { $lines.RemoveAt($lines.Count - 1) }
    if ($Block) {
        if ($lines.Count) { $lines.Add('') }
        $lines.AddRange($Block)
    }
    if (($original -join "`n") -ceq ($lines -join "`n") -and $original.Count -eq $lines.Count) { return }
    if ($script:Preview) { Write-Log "[dry-run] update $Path"; return }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    [IO.File]::WriteAllLines($Path, $lines)
    Write-Log "Updated $Path"
}

function Update-UserPath {
    param([string[]]$Prepend)
    if ($script:Preview) { Write-Log "[dry-run] prepend PATH: $($Prepend -join ';')"; return }
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $raw = $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $wanted = @($Prepend | ForEach-Object { $_.Trim().TrimEnd('\') })
        $rest = @($raw -split ';' | Where-Object { $_.Trim() -and $wanted -notcontains $_.Trim().TrimEnd('\') })
        $newPath = ($Prepend + $rest) -join ';'
        if ($raw -eq $newPath) { return }
        $key.SetValue('Path', $newPath, [Microsoft.Win32.RegistryValueKind]::ExpandString)
    } finally { $key.Dispose() }
    Write-Log "Updated User PATH: $($Prepend -join ';')"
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
