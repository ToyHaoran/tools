param([switch]$Preview)
$ErrorActionPreference='Stop'
$root='D:\TrafficMonitor'
$config=Join-Path $root 'config.ini'
$dll=Join-Path $root 'plugins\WorkTimer.dll'
if (!$Preview -and (Get-Process TrafficMonitor -ErrorAction SilentlyContinue)) {
    throw '请从托盘菜单退出 TrafficMonitor 后再运行，以免配置被覆盖。'
}
if (!(Test-Path $dll)) { throw "未找到 $dll" }
$before=[IO.File]::ReadAllText($config)
$after=$before
foreach ($key in 'show_task_bar_wnd','plugin_display_item') {
    $lines=[regex]::Matches($after,"(?m)^$key[ \t]*=[ \t]*([^\r\n]*)")
    if ($lines.Count -ne 1) { throw "配置项 $key 缺失或重复，未写入。" }
    $line=$lines[0]
    $value='true'
    if ($key -eq 'plugin_display_item') {
        $items=@($line.Groups[1].Value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($items -cnotcontains 'WorkTimerClock01') { $items+='WorkTimerClock01' }
        $value=$items -join ','
    }
    $replacement="$key = $value"
    Write-Output $replacement
    $after=$after.Remove($line.Index,$line.Length).Insert($line.Index,$replacement)
}
if ($Preview) { return }
if ($before -cne $after) {
    $backup="$config.$(Get-Date -Format yyyyMMdd-HHmmss-fff).bak"
    $temp="$config.$([guid]::NewGuid()).tmp"
    [IO.File]::WriteAllText($temp,$after,[Text.UTF8Encoding]::new($true))
    [IO.File]::Replace($temp,$config,$backup)
    Write-Output "备份：$backup"
}
Start-Process (Join-Path $root 'TrafficMonitor.exe') -WorkingDirectory $root