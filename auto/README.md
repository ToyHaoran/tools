# Windows 自动安装工具

在 `D:\home\tools\auto` 双击 `install_auto.cmd` 打开菜单，或从命令行单独执行。除 `pwsh7` 引导安装外，脚本使用 PowerShell 7。复制工具时请保留 `modules` 目录。

```powershell
.\install_auto.cmd pwsh7
.\install_auto.cmd miniconda -DryRun
.\install_auto.cmd miniconda
.\install_auto.cmd conda-fast
.\install_auto.cmd tmux
.\install_auto.cmd zoxide
```

各命令独立运行。新装或升级 Conda、改变默认环境后，重新运行 `conda-fast` 即可刷新缓存。安装完成后重新打开终端加载 PATH 和配置。

| 菜单 | 命令 | 默认行为 |
| --- | --- | --- |
| 1 | `pwsh7` | 找不到 `pwsh.exe` 时用 winget 安装并接受软件包和源协议 |
| 2 | `miniconda` | 安装到 `D:\home\miniconda3`，创建 Python 3.12 的 `tools` 环境，关闭 base 自动激活并配置默认环境 |
| 3 | `tmux` | 安装 psmux 到 `D:\home\psmux`，没有现有配置时生成 `~/.psmux.conf` |
| 4 | `zoxide` | 安装到 `D:\home\zoxide`，在 PowerShell 7 中启用 `z` |
| 5 | `check` | 手动查看 pwsh、curl、winget、tmux、zoxide 版本，安装流程不会调用它 |
| 6 | `conda-fast` | 在独立进程中激活一次环境，缓存启动变量，替换常规激活块 |

## 参数和行为

- 五个安装命令支持 `-DryRun`，仅在本地预览，不联网、不写日志、不运行 Conda。实际执行 PowerShell 安装脚本时日志保存在 `logs\`。命令失败返回非零退出码。
- `miniconda` 支持 `-BaseDir`（不能有空格）、`-EnvName`、`-PythonVersion`、`-InstallerUrl`、`-DownloadDir`、`-KeepInstaller`、`-CleanCache` 和 `-SkipPathUpdate`。创建环境前会尝试接受 Anaconda 的 main、r 和 msys2 频道条款。已有环境不会重建。
- `conda-fast` 支持 `-BaseDir`、`-EnvName`、`-ProfileDir` 和 `-CacheDir`。默认缓存位于 PowerShell 7 配置目录下的 `conda-fast-start`。缓存丢失时回退到常规激活。再次运行 `miniconda` 会恢复常规激活。
- `tmux` 和 `zoxide` 支持 `-Version`（默认 `latest`）、`-InstallDir`、`-DownloadDir`、`-Proxy`、`-NoProxy`、`-KeepZip` 和 `-SkipPathUpdate`。默认读取系统代理。指定版本时若 GitHub API 不可用，会尝试直接下载。存在参考值时检查文件大小和 SHA-256。
- `tmux` 升级前请先结束目标目录中运行的 psmux 进程。直接调用 `install_tmux.ps1` 时用 `-InitConfig` 生成初始配置。旧参数 `-SkipVerify` 仅保留兼容性。
- `zoxide` 可用 `-Cmd j` 改用 `j` 跳转，或用 `-SkipProfile` 跳过初始化。`-SkipPathUpdate` 只跳过持久 PATH 更新。
- 配置只修改指定标记块。安装器不会改动执行策略或 CMD AutoRun。若终端禁止加载配置，自动激活和目录跳转可能不生效。

```powershell
.\install_auto.cmd miniconda -EnvName work -PythonVersion 3.12
.\install_auto.cmd conda-fast -EnvName work
.\install_auto.cmd tmux -Version 3.4.0 -Proxy 127.0.0.1:7897
.\install_auto.cmd zoxide -Cmd j -SkipPathUpdate
```

## 模块

| 文件 | 职责 |
| --- | --- |
| `install_auto.cmd` | 菜单、PowerShell 7 引导、参数转发和退出码 |
| `install_*.ps1` | 各工具的安装参数、配置和执行顺序 |
| `modules/Installer.psm1` | 公共模块入口、日志、预览和外部命令执行 |
| `modules/Downloads.ps1` | 代理、版本、下载缓存、断点续传、完整性检查和解压 |
| `modules/Environment.ps1` | 用户 PATH、环境变更通知和配置块更新 |
| `modules/Versions.ps1` | 仅由 `check` 手动调用 |

## Python 可选依赖

在目标环境中执行 `python -m pip install -r .\requirements.txt`。安装器不会自动安装这些包。

## tmux 日常用法

```powershell
tmux new -s work            # 新建命名会话（psmux / pmux / tmux 三个名字等价）
tmux                        # 不命名直接开一个会话
tmux new -A -s work         # 有就 attach，没有就新建（做 Windows Terminal profile 最合适）
```

会话里常用键（前缀默认 `Ctrl-b`，和 tmux 一致）：

| 按键                                     | 作用                                                              |
| ---------------------------------------- | ----------------------------------------------------------------- |
| `Ctrl-b` `d`                         | detach：退出但不杀任务（直接关窗口也一样，只是 detach）           |
| `Ctrl-b` `%` / `Ctrl-b` `"`      | 左右 / 上下分屏                                                   |
| `Ctrl-b` `←↑↓→` / `o`          | 切换 pane                                                         |
| `Ctrl-b` `z`                         | 当前 pane 最大化 / 还原                                           |
| `Ctrl-b` `c` / `n` / `p` / `,` | 新窗口 / 下一个 / 上一个窗口 / 重命名窗口                         |
| `Ctrl-b` `[`                         | 进 copy-mode（vi 键位）：`/` 搜索、`g` `G` 首尾、`q` 退出 |
| `Ctrl-b` `]`                         | 粘贴 psmux 缓冲区（终端里更常用 `Ctrl+Shift+V` / 右键）         |
| `Ctrl-b` `r`                         | 重载 `~/.psmux.conf`（起步配置里绑的）                          |
| `Ctrl-b` `s` / `w`                 | 选会话 / 选窗口（带实时预览）                                     |
| `Ctrl-b` `?`                         | 列出全部键位                                                      |

命令行（不进会话也能用）：

```powershell
tmux ls                               # 列会话
tmux attach -t work                   # 回到会话：实时输出 + scrollback 都在
tmux capture-pane -t work -p -S -200  # 不 attach，直接抓最近 200 行屏幕输出（看日志 / 写脚本很好用）
tmux send-keys -t work 'Get-Content app.log -Wait -Tail 50' Enter   # 从外面往 pane 里敲命令
tmux new-window -t work -n log        # 在会话里再开一个窗口（比如专门看日志）
tmux kill-session -t work             # 结束会话（里面的任务一起结束）
tmux kill-server                      # 结束全部会话
```

## 推荐工作流：任务扔后台 + 随时看实时 log

```powershell
# 1) 起会话，任务在里面跑（前台跑，输出直接打在屏幕上）
tmux new -s worker
python app.py

# 2) 按 Ctrl-b d 脱离，或直接关掉 Windows Terminal —— 任务继续在后台跑

# 3) 回来看：画面和 scrollback 都在，输出实时继续刷
tmux attach -t worker

# 不想进会话、只想扫一眼最近输出：
tmux capture-pane -t worker -p -S -100

# 任务本身写日志文件的话，会话里 Ctrl-b c 开个新窗口持续跟文件最省事：
Get-Content app.log -Wait -Tail 50
```

会话「关终端不死」，但要**结束**得用 `tmux kill-session -t <name>`（或 `tmux kill-server`）；关机 / 重启也会结束。


## zoxide 日常用法

```powershell
z proj                  # 跳到访问过的、名字最匹配 "proj" 的目录
z code tools            # 多关键词：路径里同时含 code 和 tools 的候选
z                       # 不带参数：交互式从历史里选（zi 也行）
z -                     # 回到上一个目录
z ..                    # 普通 cd 也能用
zoxide query -ls        # 看整个数据库（按 frecency 排序 + 分数）
zoxide add D:\some\dir  # 手动把目录记进数据库
```
