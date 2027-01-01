# 久坐提醒

## TrafficMonitor 1.86 x64

退出 TrafficMonitor，将 `D:\home\tools\plugin\worktimer\WorkTimer.dll` 复制到 `D:\TrafficMonitor\plugins\WorkTimer.dll`，重新启动。首次使用在任务栏窗口右键 → 显示项目 → 勾选「久坐提醒」，或通过选项 → 任务栏窗口设置 → 显示设置启用。也可以在复制后、启动前用 PowerShell 7 运行：

```powershell
pwsh -File D:\home\tools\plugin\worktimer\Enable.ps1
```

它会保留现有项目，修改前备份 `D:\TrafficMonitor\config.ini`，并启动主程序。加 `-Preview` 只预览。如果已禁用插件，请在插件管理中启用。双击时间重置，右键时间打开设置；也可在插件管理中打开选项。字号、布局和颜色由宿主统一管理，插件不采样背景或自动改色。若显示跳秒，请把宿主监控间隔设为 1000 ms 或更短。配置在 `D:\TrafficMonitor\plugins\WorkTimer.ini`。仅隐藏显示项不等于停止提醒；不用时请暂停或禁用插件。

默认工作 60 分钟提醒一次，重置后开启新一轮；支持每日 HH:MM、倒计时（秒或分:秒）、三种声音试听，约 30 秒内每 4 秒重复。暂停或重置停止重复。倒计时期间工作时间继续累计，结束后恢复显示工作时间。

## 独立文字、对齐与样式（v1.5）

右键时间 → 显示设置（文字、对齐与样式）。第一行设置时间前缀和整行时间的对齐，其余六行编辑占位符文字。每行可独立勾选加粗、斜体、下划线、删除线，支持叠加。第一行样式同时作用于前缀和时间数字。不勾选时沿用宿主字体，旧配置默认不勾选。默认居中，也可各选左对齐、右对齐或跟随 TrafficMonitor。「全部使用时间的对齐方式」只复制对齐，不会覆盖文字或样式。确定后宿主通常在下一秒重算宽度。

升级时从宿主 `D:\TrafficMonitor\config.ini` 读取已保存的任务栏标签。首次确定后，插件文字、对齐和样式保存在 `D:\TrafficMonitor\plugins\WorkTimer.ini`，不会写回宿主。清空占位符文字并确定即可留白。选择「跟随 TrafficMonitor」会切回原生显示，使用宿主保存的标签和对齐规则，插件文字和样式会保留但暂不使用。

右键网速 → 显示项目 → 勾选或取消「空白占位符 1～6」。占位符本身不触发计时操作。双击重置、右键设置请点击时间。

在「选项 → 任务栏窗口设置 → 显示设置」调整顺序。双行模式每两项一列，例如将「空白占位符 1、久坐提醒、上传、下载、CPU、内存」依次排列，左列上行留空、下行显示时间。

## 构建与测试

在 x64 PowerShell 7 中使用 Zig 0.13.0 和本机 1.86 的原始接口头，不需要 MFC。编译只更新工作目录，替换运行目录 DLL 前请退出宿主。

```powershell
Set-Location D:\home\tools\plugin\worktimer
python -m pip install --target "$env:TEMP\WorkTimerZig" ziglang==0.13.0
& D:\home\tools\plugin\worktimer\build.ps1
& "$env:TEMP\WorkTimerZig\ziglang\zig.exe" cc -std=c++17 -fno-rtti -fno-exceptions -I D:\home\TrafficMonitor-1.86\include tests.cpp -lgdi32 -luser32 -o tests.exe
& D:\home\tools\plugin\worktimer\tests.exe
```