#Requires -Version 7.0
"pwsh     $($PSVersionTable.PSVersion)"
foreach ($tool in 'curl','winget','tmux','zoxide') {
    $exe = (Get-Command "$tool.exe" -CommandType Application -ErrorAction SilentlyContinue).Source
    if (!$exe) {
        $exe = @{
            curl = "$env:SystemRoot\System32\curl.exe"
            winget = "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe"
            tmux = 'D:\home\psmux\tmux.exe'
            zoxide = 'D:\home\zoxide\zoxide.exe'
        }[$tool]
    }
    $flag = if ($tool -eq 'tmux') { '-V' } else { '--version' }
    $version = if (Test-Path -LiteralPath $exe) { @(& $exe $flag 2>&1)[0] } else { 'not found' }
    '{0,-8} {1}' -f $tool, $version
}
