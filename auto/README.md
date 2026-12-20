# Miniconda 一键安装脚本

位置：`D:\home\tools\python\`

| 文件                      | 说明                                                                                                                                                                                  |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `install_auto.cmd`      | 统一入口（纯 cmd；双击弹菜单，一项完成后回到菜单直到 `q` 退出；带子命令直接跑）：`pwsh7` / `miniconda` / `tmux` / `zoxide` / `conda-fast` / `check`，见下文「统一入口 install_auto.cmd」 |
| `install_miniconda.ps1` | 主脚本（下载 → 静默安装 → 建环境 → 设为默认 → 验证），**幂等**，可重复运行；需要 PowerShell 7（`#Requires -Version 7.0`）                                                 |
| `install_conda_fast.ps1` | conda fast-start 生成器：跑一次 `conda` hook + `conda activate <env>`，把结果缓存到 `Documents\PowerShell\conda-fast-start\conda-activate-<env>.ps1`，并把 pwsh 7 两个 profile 改成加载缓存 → 验证，**幂等**；日志 `logs\conda_fast_*.log`，见下文「pwsh 启动慢」 |
| `requirements.txt`      | 常用第三方包清单（pandas、duckdb、copyparty 等），`pip install -r` 一键安装，见下文「常用第三方包」                                                                                 |
| `logs\`                 | 每次运行的日志（`install_yyyyMMdd_HHmmss.log`）；`-DryRun` 只打印到控制台，不改动系统也不写日志                                                                                   |

## 快速开始

双击 `install_auto.cmd` 选 `2`（或 `install_auto.cmd miniconda`），也可以在 PowerShell 7（`pwsh`）中直接跑：

```powershell
pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_miniconda.ps1
```

先看它要做什么（不改动系统）：

```powershell
pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_miniconda.ps1 -DryRun
```

## 工具版本自检

双击 `install_auto.cmd` 选 `5`（或在任意终端里运行 `D:\home\tools\auto\install_auto.cmd check`），一次性打印各安装脚本会用到的所有外部工具版本：

| 分组                         | 工具                                                                                                        |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------- |
| shell（脚本宿主 + 双击入口） | `pwsh`（PowerShell 7，`pwsh --version`）                                                                |
| 下载 / 安装助手              | `curl.exe --version`、`winget --version`                                                                |
| conda / python               | base 的 `conda --version`、环境里的 `python -V` 与 `pip --version`、PATH 上 `python` 实际解析到哪个 |
| psmux / tmux                 | `psmux -V`、`tmux -V`、`pmux -V`（三者都输出 `tmux 3.4.0 / psmux 3.4.0 (hash date)`）               |

本机输出示例：

```text
======================= tool versions =======================
  date    : 2026/12/20 周日 22:19:27.24
  windows : Microsoft Windows [Version 10.0.26320.10137]
  host    : TONY2048 (user: 94879)

--- shell (script host + double-click launchers) -------------
  pwsh               PowerShell 7.7.1   [C:\Users\94879\AppData\Local\Microsoft\WindowsApps\Microsoft.PowerShell_8wekyb3d8bbwe\pwsh.exe]

--- download / install helpers -------------------------------
  curl               curl 8.23.0 (Windows) libcurl/8.23.0 Schannel zlib/1.3.2 WinIDN WinLDAP   [C:\Windows\System32\curl.exe]
  winget             v1.30.320   [C:\Users\94879\AppData\Local\Microsoft\WindowsApps\winget.exe]

--- conda / python -------------------------------------------
  conda (base)       conda 26.10.0   [D:\home\miniconda3\Scripts\conda.exe]
  python (env)       Python 3.12.16   [D:\home\miniconda3\envs\tools\python.exe]
  pip (env)          pip 26.2.2 from D:\home\miniconda3\envs\tools\Lib\site-packages\pip (python 3.12)   [D:\home\miniconda3\envs\tools\python.exe]
  python (PATH)      Python 3.12.16   [D:\home\miniconda3\envs\tools\python.exe]

--- psmux / tmux ---------------------------------------------
  psmux              tmux 3.4.0 / psmux 3.4.0 (20aa1d7 2026-10-13)   [D:\home\psmux\psmux.exe]
  tmux               tmux 3.4.0 / psmux 3.4.0 (20aa1d7 2026-10-13)   [D:\home\psmux\tmux.exe]
  pmux               tmux 3.4.0 / psmux 3.4.0 (20aa1d7 2026-10-13)   [D:\home\psmux\pmux.exe]
```

说明：

- **只读**：不安装、不改系统、不写日志；结尾 `pause`（双击后窗口不会闪退）。
- 每行格式是 `工具名  版本  [exe 路径]`；找不到显示 `(not found)`（方括号里是预期位置），exe 在但没输出显示 `(no version output)`。
- 查找顺序：先 `where <exe>`（PATH），再固定位置（`%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe`、`%ProgramFiles%\PowerShell\7\pwsh.exe`、`%SystemRoot%\System32\curl.exe` 等）；conda、环境 python/pip、psmux/tmux/pmux 直接看固定目录。
- 路径假定与安装脚本默认值一致（`D:\home\miniconda3`、环境 `tools`、`D:\home\psmux`）；改过 `-BaseDir` / `-EnvName` / `-InstallDir` 的话，改脚本顶部那三个 `set` 即可。
- 纯 cmd 实现、不依赖 PowerShell，所以在 pwsh 还没装或执行策略受限的机器上也能跑。

## 常用第三方包

环境装好后，常用包都在 `D:\home\tools\python\requirements.txt` 里（按用途分组、带注释），装到当前激活的 conda 环境（默认 `tools`）：

```powershell
pip install -r D:\home\tools\auto\requirements.txt        # 安装（已装的自动跳过）
pip install -U -r D:\home\tools\auto\requirements.txt     # 全部升级到最新
pip freeze > D:\home\tools\auto\requirements.lock.txt     # 导出当前环境完整快照（含间接依赖）
```

若默认环境不是 `tools`，先 `conda activate tools`（或用 `D:\home\miniconda3\envs\tools\python.exe -m pip install -r ...`）。

清单内容：

| 分组         | 包                                                                      |
| ------------ | ----------------------------------------------------------------------- |
| 数据处理     | `pandas` `numpy` `duckdb` `pyarrow` `openpyxl` `xlsxwriter` |
| 网络 / 抓取  | `requests` `httpx` `beautifulsoup4` `lxml`                      |
| 文件服务/Web | `copyparty` `flask` `fastapi` `uvicorn`                         |
| 命令行工具   | `rich` `tqdm` `click` `pyyaml` `python-dotenv`                |
| 图像/可视化  | `pillow` `matplotlib`                                               |
| 交互 / 开发  | `ipython` `pytest`                                                  |

另有一组**注释掉的可选大件**（`jupyterlab`、`scikit-learn`、`sqlalchemy`、`playwright`、`selenium`），需要时取消注释再装即可。

小抄：

```powershell
copyparty -v .::r                 # 当前目录只读分享，默认端口 3923，浏览器开 http://127.0.0.1:3923
copyparty -v .::A                 # 可读写分享（含管理权限，仅限可信网络）
copyparty -h                      # 全部参数
python -c "import duckdb; print(duckdb.sql('select 42').fetchall())"
```

## 参数

| 参数                | 默认值                                                                       | 说明                                                            |
| ------------------- | ---------------------------------------------------------------------------- | --------------------------------------------------------------- |
| `-BaseDir`        | `D:\home\miniconda3`                                                       | Miniconda 安装根目录（**不能含空格**，NSIS `/D=` 限制） |
| `-EnvName`        | `tools`                                                                    | 要创建并设为默认的 conda 环境名                                 |
| `-PythonVersion`  | `3.12`                                                                     | 环境 Python 版本（如 `3.13`）                                 |
| `-InstallerUrl`   | `https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe` | 安装包地址，可换成镜像                                          |
| `-DownloadDir`    | `%TEMP%\miniconda_setup`                                                   | 安装包缓存目录（断点续传、校验大小后再装）                      |
| `-DryRun`         | —                                                                           | 只打印将执行的操作，不改动系统                                  |
| `-CleanCache`     | —                                                                           | 完成后执行 `conda clean --all -y`                             |
| `-KeepInstaller`  | —                                                                           | 保留下载的安装包（默认安装成功后删除）                          |
| `-SkipPathUpdate` | —                                                                           | 不修改用户 PATH                                                 |

示例：

```powershell
# 换环境名 / 换 Python 版本 / 顺手清缓存
.\install_miniconda.ps1 -EnvName tools -PythonVersion 3.13 -CleanCache

# 装到别的盘
.\install_miniconda.ps1 -BaseDir E:\miniconda3 -EnvName tools

# 用镜像源（示例，按需替换）
.\install_miniconda.ps1 -InstallerUrl https://mirrors.tuna.tsinghua.edu.cn/anaconda/miniconda/Miniconda3-latest-Windows-x86_64.exe
```

## 脚本做了什么

1. **下载安装包**：优先 `curl.exe -L --retry 5 -C -`（断点续传），无 curl 时退回 `Invoke-WebRequest`；用 `curl -I` 取远端 `Content-Length` 校验本地文件是否完整。
2. **静默安装**：`/InstallationType=JustMe /RegisterPython=0 /AddToPath=0 /S /D=<BaseDir>`（不注册 python、不改 PATH，全部由脚本自己管理）。
3. **接受 Anaconda 频道服务条款**：`conda tos accept` 作用于 `pkgs/main`、`pkgs/r`、`pkgs/msys2`（conda 25+/26.x 非交互创建环境必需；老版本 conda 不支持该子命令时自动忽略）。
4. **创建环境**：`conda create -y -n <EnvName> python=<PythonVersion>`。
5. **PowerShell 7（pwsh）是前置条件**：本脚本只支持 pwsh 7（开头的 `#Requires -Version 7.0` 会拒绝 5.1）；没装 pwsh 时先运行 `install_auto.cmd pwsh7`（已从本脚本拆出）。
6. **设为默认环境**：
   - `conda config --set auto_activate false`（不自动激活 base）；
   - `conda init pwsh` 写入钩子到 `Documents\PowerShell\profile.ps1`；
   - 在 `Documents\PowerShell\Microsoft.PowerShell_profile.ps1`（pwsh 7）追加自动激活块（`try { conda activate <Env> } catch { }`），用标记行 `# >>> default conda env: <Env> >>>` / `# <<< ... <<<` 包裹，重复运行只替换不叠加；
   - 执行策略：先看**生效**策略（`Get-ExecutionPolicy`），已经允许本地脚本（`RemoteSigned`/`Unrestricted`/`Bypass`，例如 pwsh 7 MSIX 的 `LocalMachine = RemoteSigned`）就不再改；否则若 CurrentUser 是 `Undefined/Restricted/AllSigned` 就设为 `RemoteSigned`，保证 profile 会被加载；
   - **用户 PATH 前置**：`<env>`、`<env>\Scripts`、`<env>\Library\bin`、`<base>\condabin`（直接读写注册表 `HKCU\Environment\Path`，保留 `REG_EXPAND_SZ`，并广播 `WM_SETTINGCHANGE` 让新开的终端/资源管理器生效）。
7. **验证**：输出环境 `python -V`、`pip --version`、`pwsh` 路径与版本（即脚本运行宿主）、检查 PATH 是否含环境目录、检查 pwsh 7 profile 的自动激活块是否存在。

## 重要注意事项

**不要把 conda 钩子写进 cmd 的 AutoRun**（`HKCU\Software\Microsoft\Command Processor\AutoRun`）。它会对**每一次** `cmd /c ...` 调用生效，和各类工具链的 shell 探测叠加会造成进程风暴。脚本会主动清理包含 `conda` 的 AutoRun；cmd 里靠 PATH 就能拿到正确的 `python`，需要 conda 变量时手动 `conda activate <Env>`。

运行完要**重开终端 / 重启 IDE** 才会加载新的 PATH 与 profile。

非管理员权限即可（JustMe 安装 + 用户级 PATH）。

环境创建/安装包下载需要联网；国内网络慢时可换 `-InstallerUrl` 镜像。若创建环境时下载慢，可先配置 conda 镜像源（本脚本不自动改 condarc）。

## 手工排查

```powershell
D:\home\miniconda3\Scripts\conda.exe env list        # 环境列表
D:\home\miniconda3\Scripts\conda.exe info --base     # base 路径
Get-Content "$env:USERPROFILE\Documents\PowerShell\profile.ps1"                  # pwsh 7 的 conda 钩子
Get-Content "$env:USERPROFILE\Documents\PowerShell\Microsoft.PowerShell_profile.ps1"   # pwsh 7：自动激活 + helpers
[Environment]::GetEnvironmentVariable('Path','User')
```

---

# psmux（Windows 原生 tmux）

位置：`D:\home\tools\python\`

| 文件                 | 说明                                                                                             |
| -------------------- | ------------------------------------------------------------------------------------------------ |
| `install_tmux.ps1` | 主脚本（下载 → 校验 → 解压 → 加 PATH → 可选配置 → 冒烟测试），**幂等**，可重复运行    |
| `logs\`            | 每次运行的日志（`tmux_yyyyMMdd_HHmmss.log`）；`-DryRun` 只打印到控制台，不改动系统也不写日志 |

**是什么**：用 Rust + ConPTY 从零写的 Windows 原生终端复用器，命令 / 键位 / 配置都照 tmux 来（包里自带 `psmux.exe`、`pmux.exe`、`tmux.exe` 三个等价入口，直接敲 `tmux` 就行）。会话跑在后台 server 进程里，关掉 Windows Terminal 只是 detach，任务继续跑，`tmux attach` 回来就能看到实时输出和 scrollback。仓库：[https://github.com/psmux/psmux](https://github.com/psmux/psmux)

本机已装好：`D:\home\psmux\`（psmux 3.4.0），该目录已前置进用户 PATH，起步配置写在 `%USERPROFILE%\.psmux.conf`。

## 安装

双击 `install_auto.cmd` 选 `3`（或 `install_auto.cmd tmux`，固定带 `-InitConfig`），也可以在 PowerShell 7（`pwsh`）中：

```powershell
pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_tmux.ps1 -InitConfig
```

先看它要做什么（不改动系统）：

```powershell
pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_tmux.ps1 -DryRun
```

## 参数

| 参数                | 默认值                 | 说明                                                                                                                |
| ------------------- | ---------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `-InstallDir`     | `D:\home\psmux`      | 安装目录（三个 exe + README.md / LICENSE 直接放这里）                                                               |
| `-Version`        | `latest`             | 要装的版本；`latest` 走 GitHub API 查最新，也可显式写 `3.4.0`                                                   |
| `-DownloadDir`    | `%TEMP%\psmux_setup` | zip 缓存目录（断点续传，大小 / 哈希校验通过才装）                                                                   |
| `-Proxy`          | 系统代理               | GitHub 下载代理，如 `http://127.0.0.1:7897`；默认自动读 Windows（WinINET）系统代理，`-NoProxy` 强制直连         |
| `-DryRun`         | —                     | 只打印将执行的操作，不改动系统、不写日志                                                                            |
| `-KeepZip`        | —                     | 保留下载的 zip（默认装完删除）                                                                                      |
| `-SkipPathUpdate` | —                     | 不改用户 PATH                                                                                                       |
| `-InitConfig`     | —                     | 仅当 `~/.psmux.conf`、`~/.psmuxrc`、`~/.tmux.conf`、`~/.config/psmux/psmux.conf` 都不存在时，写一份起步配置 |
| `-SkipVerify`     | —                     | 跳过 detach/attach 冒烟测试（版本检查仍会做）                                                                       |

## 脚本做了什么

1. **定位版本**：`/releases/latest`（或 `-Version` 指定的 tag）取版本号和本机架构对应的资产（x64 / arm64 / x86 → `psmux-v<ver>-windows-<arch>.zip`）。
2. **下载**：`curl.exe -L --retry 5 --max-time 900`，已下了一半时 `-C -` 续传；代理取 `-Proxy`，否则读 `HKCU\...\Internet Settings` 的 `ProxyEnable/ProxyServer`；无 curl 时退回 `Invoke-WebRequest`。
3. **校验**：比对 GitHub API 给出的资产大小 + 内置 SHA256 表（`3.4.0|x64` = `a66b6be7…0f721`，来自 winget 清单）；表里没有的版本只校验大小并打印实际 SHA256。
4. **解压安装**：先解到 `DownloadDir\extract`，再把 `psmux.exe`、`pmux.exe`、`tmux.exe`、`README.md`、`LICENSE` 复制进 `-InstallDir`。**覆盖前**用 `psmux ls` 检查是否有会话在跑：有会话就报错并提示先 `tmux kill-server`（不动你的会话）；只有 psmux 空闲的 warm server（没有会话）时直接把它停掉再继续。
5. **写 PATH**：把 `-InstallDir` 前置进 `HKCU\Environment\Path`（保留 `REG_EXPAND_SZ`、去重、已在最前则跳过），并广播 `WM_SETTINGCHANGE` 让新终端生效。
6. **可选配置**（`-InitConfig`）：按 psmux 的搜索顺序（`~/.psmux.conf` → `~/.psmuxrc` → `~/.tmux.conf` → `~/.config/psmux/psmux.conf`）检查，**任何一个已存在就不动**；否则写 `~/.psmux.conf`（`mouse on`、`history-limit 50000`、`base-index 1`、`pane-base-index 1`、`renumber-windows on`、状态栏、`Prefix + r` 重载配置）。
7. **验证**：`psmux -V` / `tmux -V`；检查用户 PATH 是否含安装目录；检查 `pwsh` 是否存在（没有则提示先运行 `install_auto.cmd pwsh7`）；打印当前生效的配置文件；最后跑**冒烟测试**：`new-session -d` 建后台会话 → `ls` 能看到 → `send-keys` 敲一条 `Write-Output psmux_smoke_ok` → `capture-pane -p` 抓到这行输出 → `show-options -g history-limit` 确认配置生效 → `kill-session`。这条链路就是「任务扔后台、随时抓屏看日志」的最小闭环。

## 日常用法（和 tmux 一样）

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

## 注意事项

- **pane 里的 shell 是 PowerShell 7**：本机已装 `pwsh`（`install_auto.cmd pwsh7` / `winget install --id Microsoft.PowerShell`），psmux 自动拿它当 pane 里的 shell（冒烟测试的 pane 里 `$PSVersionTable.PSVersion` = 7.7.1，且 pwsh profile 会自动 `conda activate tools`）；没装 pwsh 时先运行 `install_auto.cmd pwsh7`。想换 shell 在 `~/.psmux.conf` 写 `set -g default-shell cmd`（或 `powershell` / `wsl` / `"C:/Program Files/Git/bin/bash.exe"`）。
- **GitHub 下载需要代理**：本机 curl 直连 release 资产会被重置连接，脚本默认自动读系统代理（WinINET，`127.0.0.1:7897`）；代理换了用 `-Proxy` 指定。
- **状态目录** `~/.psmux\`：server 注册表、日志、`config-warnings.log`（配置里写错或不支持的行记在这里，启动时状态栏也会提示——不会让整份配置失效，其余行照常加载）。
- **warm pool（空闲内存）**：psmux 默认预启动几个备用 shell 让 `new-session` / `new-window` 秒开，代价是空闲时常驻一个 server + 备用 shell（每个备用进程约 100 MB 工作集）。对「只扔后台任务 + 看日志」的用法可以在 `~/.psmux.conf` 里 `set -g warm-pool-size 0` 关掉（会话创建略慢一点，几乎不占空闲内存）。
- **升级**：再跑一次脚本即可（同版本会跳过下载 / 解压，新版本覆盖三个 exe）。覆盖前需没有正在运行的会话，否则先 `tmux kill-server`。
- **卸载**：`tmux kill-server` → 删 `D:\home\psmux` → 从用户 PATH 去掉这一项 → 按需删 `%USERPROFILE%\.psmux.conf` 与 `%USERPROFILE%\.psmux`。
- 原有 `.tmux.conf` 可直接复用（不认识的选项打一行警告后跳过）；`.psmux.conf` 优先级高于 `.tmux.conf`。

## 手工排查

```powershell
D:\home\psmux\psmux.exe -V                        # 版本
(Get-Command tmux).Source                         # 实际解析到的 tmux.exe
[Environment]::GetEnvironmentVariable('Path','User')
Get-Content "$env:USERPROFILE\.psmux.conf"        # 当前生效的配置
Get-Content "$env:USERPROFILE\.psmux\config-warnings.log" -ErrorAction SilentlyContinue
Get-Process psmux,pmux,tmux -ErrorAction SilentlyContinue
Get-ChildItem D:\home\tools\auto\logs\tmux_*.log | Sort-Object LastWriteTime | Select-Object -Last 1 | Get-Content
```

---

# PowerShell 7（系统默认 shell）

本机的 PowerShell 已统一到 7（`install_auto.cmd pwsh7` 用 winget 装 `Microsoft.PowerShell`，MSIX 版，`pwsh.exe`）：

| 项目                                    | 现状                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| --------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Windows Terminal 默认 profile           | `defaultProfile` = PowerShell 7 的 GUID `{574e775e-4f2a-5b96-ac1e-a2962a402336}`，新开标签直接进 pwsh 7                                                                                                                                                                                                                                                                                                                                                                                    |
| Anaconda PowerShell Prompt (miniconda3) | `commandline` 从 `powershell.exe …` 改成 `pwsh.exe -ExecutionPolicy Bypass -NoExit -Command & 'D:\home\miniconda3\shell\condabin\conda-hook.ps1' ; conda activate 'D:\home\miniconda3'`（仍然激活 base，符合这个名字的语义）                                                                                                                                                                                                                                                            |
| pwsh 的 conda 钩子                      | `Documents\PowerShell\profile.ps1`：`# >>> conda fast-start >>>` 块（由 `auto\install_conda_fast.ps1` 生成），dot-source `conda-fast-start\conda-activate-tools.ps1` 完成钩子 + 激活；原 `conda init pwsh` 的 `#region conda initialize` 块已被替换（原因见下方「pwsh 启动慢」）                                                                                                                                                                            |
| pwsh 的默认环境 / helpers               | `Documents\PowerShell\Microsoft.PowerShell_profile.ps1`：`# >>> default conda env: tools >>>` 块现在只有注释（环境由 `conda-fast-start\conda-activate-tools.ps1` 激活）+ 从旧 profile 迁过来的 `unix-like helpers`（`ll` 别名、把 `D:\Git\bin` 临时加进会话 PATH）                                                                                                                                                                                                   |
| 统一入口                                | `install_auto.cmd`（纯 cmd，pwsh 缺失时也能跑）：双击弹菜单 `1 pwsh7 / 2 miniconda / 3 tmux / 4 zoxide / 5 check / 6 conda-fast / q quit`，一项完成后自动回到菜单直到 `q` 退出（无 `pause`）；带子命令直接执行，跑完打印 `ExitCode` 即退出。`miniconda`/`tmux`/`zoxide`/`conda-fast` 只用 `pwsh.exe`，没装会提示先跑 `install_auto.cmd pwsh7`（不再回退 5.1）                                                                                                                                          |
| 安装 PowerShell 7                       | `install_auto.cmd pwsh7`（纯 cmd）：`pwsh` 已装（PATH、`%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe`、`%ProgramFiles%\PowerShell\7\pwsh.exe`）→ 打印版本并跳过；没装 → `winget install --id Microsoft.PowerShell --exact --source winget --silent --accept-package-agreements --accept-source-agreements`，装完再探测一次并验证 `pwsh --version`；没 winget → 打 WARN、给出 GitHub releases 链接、退出码 1；`-DryRun` 只打印计划。`install_miniconda.ps1` 不再负责装 pwsh |
| psmux 的 pane                           | `pwsh` 存在就默认用它当 pane 里的 shell（实测 pane 里 `$PSVersionTable.PSVersion` = 7.7.1，`CONDA_DEFAULT_ENV` = `tools`）                                                                                                                                                                                                                                                                                                                                                             |

## 统一入口 install_auto.cmd

`D:\home\tools\auto\install_auto.cmd` 是唯一的 cmd 入口（原来的 `install_pwsh7.cmd` / `install_miniconda.cmd` / `install_tmux.cmd` / `install_zoxide.cmd` / `check_versions.cmd` 已合并进来并删除）：

| 子命令                                         | 作用                                                                                                                                                  |
| ---------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `install_auto.cmd`（无参数，双击）           | 菜单：`1` pwsh7、`2` miniconda、`3` tmux、`4` zoxide、`5` check、`6` conda-fast、`q` 退出；一项完成后自动回到菜单（没有 "Press any key"），直到输入 `q` |
| `install_auto.cmd pwsh7 [-DryRun]`           | 没装 PowerShell 7 时用 winget 装；已装则打印版本并跳过                                                                                                |
| `install_auto.cmd miniconda [-DryRun] [...]` | 调 `install_miniconda.ps1`，后面的参数原样透传                                                                                                      |
| `install_auto.cmd tmux [-DryRun] [...]`      | 调 `install_tmux.ps1`，固定带 `-InitConfig`                                                                                                       |
| `install_auto.cmd zoxide [-DryRun] [...]`    | 调 `install_zoxide.ps1`                                                                                                                             |
| `install_auto.cmd conda-fast [-DryRun] [...]`| 调 `install_conda_fast.ps1`（仓库副本，git 管理；只有仓库副本不存在时才回退 `Documents\PowerShell\conda-fast-start\gen.ps1`）：重新生成 conda fast-start 缓存并改写 pwsh 7 profile（升级 conda / 新建删除环境 / 重跑 `miniconda` 或 `conda init pwsh` 后跑一次；参数透传，如 `-DryRun`、`-EnvName`、`-BaseDir`）；两个脚本都找不到时退出码 1 |
| `install_auto.cmd check`                     | 只读：打印 `pwsh` / `curl` / `winget` / `tmux` / `zoxide` 版本                                                                              |
| `install_auto.cmd help`                      | 用法                                                                                                                                                  |

```bat
install_auto.cmd pwsh7 -DryRun
install_auto.cmd miniconda -DryRun
install_auto.cmd zoxide -DryRun -Cmd cd
install_auto.cmd conda-fast -DryRun
```

新机器上的顺序：`install_auto.cmd pwsh7` → `install_auto.cmd miniconda` → `install_auto.cmd tmux` / `install_auto.cmd zoxide`。`pwsh7` 和 `check` 是纯 cmd（不依赖 pwsh）；其余子命令找不到 `pwsh.exe` 时提示先跑 `install_auto.cmd pwsh7`，退出码 1。每个子命令结束都会打印 `ExitCode=<n>`；带子命令（命令行模式）跑完直接退出（无 pause、不回菜单），无参数（菜单模式）则自动回到菜单直到 `q`。

要点：

- **`powershell.exe`（5.1）系统组件仍在**（它是 Windows 的一部分，不能卸载），但本目录的脚本已不再支持 5.1：所有入口只走 `pwsh`，`conda init pwsh`、profile 自动激活、zoxide 集成也只写 `Documents\PowerShell\...`；`Documents\WindowsPowerShell\...` 里以前留下的旧配置不会被删除，也不会再更新。
- pwsh（MSIX）的执行策略：`Get-ExecutionPolicy` 生效值是 `LocalMachine = RemoteSigned`，`CurrentUser` 显示 `Undefined`；profile 能正常加载。`Set-ExecutionPolicy -Scope CurrentUser` 在 pwsh 下会报 `Could not find file 'Documents\PowerShell\powershell.config.json'`（MSIX 的已知坑），所以 `install_miniconda.ps1` 现在先看生效策略，已允许本地脚本就不去动它。
- 首次在 pwsh 里写入新建的 `Documents\PowerShell` 目录时偶尔会碰到一次 `FileNotFoundException`，`install_miniconda.ps1` 写 profile 已带 3 次重试 + `.NET WriteAllLines` 兜底。
- **pwsh 启动慢（已优化，2.4 s → 0.6 s）**：`conda init pwsh` 的钩子（`conda.exe shell.powershell hook`）和自动激活块里的 `conda activate tools` 每次开 shell 各要起一次 `conda.exe`（背后是 Python 进程，约 0.8 s/次）；再加上 `Import-Module Conda.psm1` 约 0.24 s、`zoxide init` 约 0.06 s，带 profile 启动一共约 2.4 s（`-NoProfile` 基线约 0.34 s）。`auto\install_conda_fast.ps1` 把这两步**只跑一次**，结果缓存到 `Documents\PowerShell\conda-fast-start\conda-activate-tools.ps1`（=`conda-hook.ps1` 静态钩子 + `conda activate` 前置的 6 个 env PATH 目录 + `CONDA_*` 变量），并把两个 profile 改成加载缓存（`#region conda initialize` → `# >>> conda fast-start >>>`，`default conda env` 块 → 注释）。**升级 conda / 新建或删除环境 / 重跑 `install_miniconda.ps1` 或 `conda init pwsh` 之后要再跑一次**：`install_auto.cmd conda-fast`（菜单里是 `6`；等价于 `pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_conda_fast.ps1`，`-DryRun` 只打印；脚本自带验证：新开 pwsh dot-source 缓存后检查 `CONDA_PREFIX` / `python` 指向 / 提示符里的 `(tools)`）。**脚本本身在仓库里**（`auto\install_conda_fast.ps1`，git 管理，日志 `logs\conda_fast_*.log`），新机器拉仓库即可，不用手动拷；**生成物**（缓存 `conda-activate-tools.ps1` + 两个 profile）留在 `Documents\PowerShell\`，不进 git。缓存文件开头有 `# >>> conda fast-start cache >>>` 标记，坏了删掉它，`profile.ps1` 会回退到 conda 自带的慢路径。

验证（新开一个 pwsh 7 窗口）：

```powershell
$PSVersionTable.PSVersion      # 7.7.1
$env:CONDA_DEFAULT_ENV          # tools
(Get-Command python).Source     # D:\home\miniconda3\envs\tools\python.exe
(Get-Alias ll).Definition       # Get-ChildItem
(Get-Command bash).Source       # D:\Git\bin\bash.exe
```

---

# zoxide（会记住常用目录的 cd）

位置：`D:\home\tools\auto\`

| 文件                   | 说明                                                                                               |
| ---------------------- | -------------------------------------------------------------------------------------------------- |
| `install_zoxide.ps1` | 主脚本（下载 → 校验 → 解压 → 加 PATH → 写 profile 集成 → 验证），**幂等**，可重复运行   |
| `logs\`              | 每次运行的日志（`zoxide_yyyyMMdd_HHmmss.log`）；`-DryRun` 只打印到控制台，不改动系统也不写日志 |

**是什么**：zoxide 是 Rust 写的「会学习的 cd」：按 frecency（访问频率 + 最近访问）给目录打分，`z <关键词>` 直接跳到最匹配的目录，不用记完整路径。仓库：[https://github.com/ajeetdsouza/zoxide](https://github.com/ajeetdsouza/zoxide)

装完默认在 `D:\home\zoxide\zoxide.exe`（`-InstallDir` 默认值），该目录前置进用户 PATH；pwsh 7 的 profile（`Documents\PowerShell\Microsoft.PowerShell_profile.ps1`）里有一个 `# >>> zoxide init >>>` 块加载 `zoxide init powershell`（`z` 命令就是这么来的）。

## 安装

双击 `install_auto.cmd` 选 `4`（或 `install_auto.cmd zoxide`），也可以在 PowerShell 7（`pwsh`）中：

```powershell
pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_zoxide.ps1
```

先看它要做什么（不改动系统）：

```powershell
pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_zoxide.ps1 -DryRun
```

## 参数

| 参数                | 默认值                     | 说明                                                                                                        |
| ------------------- | -------------------------- | ----------------------------------------------------------------------------------------------------------- |
| `-InstallDir`     | `D:\home\zoxide`         | 安装目录（`zoxide.exe` + README.md / LICENSE / CHANGELOG.md 直接放这里）                                  |
| `-Version`        | `latest`                 | 要装的版本；`latest` 走 GitHub API 查最新，也可显式写 `0.11.0`                                          |
| `-DownloadDir`    | `%TEMP%\zoxide_setup`    | zip 缓存目录（断点续传，大小 / 哈希校验通过才装）                                                           |
| `-Proxy`          | 系统代理                   | GitHub 下载代理，如 `http://127.0.0.1:7897`；默认自动读 Windows（WinINET）系统代理，`-NoProxy` 强制直连 |
| `-DryRun`         | —                         | 只打印将执行的操作，不改动系统、不写日志                                                                    |
| `-KeepZip`        | —                         | 保留下载的 zip（默认装完删除）                                                                              |
| `-SkipPathUpdate` | —                         | 不改用户 PATH                                                                                               |
| `-SkipProfile`    | —                         | 不改 PowerShell profile（不写 shell 集成，`z` 命令不会存在）                                              |
| `-Cmd`            | （空 = zoxide 默认 `z`） | `zoxide init powershell --cmd <Cmd>` 的跳转命令名：`cd` = 内置 `cd` 也走历史跳转，`j` = 改用 `j`  |

## 脚本做了什么

1. **定位版本**：`/releases/latest`（或 `-Version` 指定的 tag）取版本号和本机架构对应的资产（x64 → `x86_64`、arm64 → `aarch64`，资产名 `zoxide-<ver>-<arch>-pc-windows-msvc.zip`）。
2. **下载**：`curl.exe -L --retry 5 --max-time 900`，已下了一半时 `-C -` 续传；代理取 `-Proxy`，否则读 `HKCU\...\Internet Settings` 的 `ProxyEnable/ProxyServer`；无 curl 时退回 `Invoke-WebRequest`。
3. **校验**：比对 GitHub API 给出的资产大小 + SHA256（API 资产 `digest` 优先，退回脚本内置表：`0.11.0|x64` = `cfc6e70f…25c6e8`、`0.11.0|arm64` = `210038c6…1fafd37`）；两者都没有时只校验大小并打印实际 SHA256。
4. **解压安装**：先解到 `DownloadDir\extract`，再把 `zoxide.exe`（+ `README.md`、`LICENSE`、`CHANGELOG.md`）复制进 `-InstallDir`。
5. **写 PATH**：把 `-InstallDir` 前置进 `HKCU\Environment\Path`（保留 `REG_EXPAND_SZ`、去重、已在最前则跳过），并广播 `WM_SETTINGCHANGE` 让新终端生效。
6. **写 shell 集成**：往 `Documents\PowerShell\Microsoft.PowerShell_profile.ps1`（pwsh 7）追加标记块，重复运行只替换不叠加（内容没变则跳过）：

   ```powershell
   # >>> zoxide init >>>
   # Auto-generated by install_zoxide.ps1 - "z <keyword>" jumps to directories by history
   if (-not (Get-Command zoxide -ErrorAction SilentlyContinue)) { $env:Path = 'D:\home\zoxide;' + $env:Path }
   Invoke-Expression (& { (zoxide init powershell | Out-String) })
   # <<< zoxide init <<<
   ```

   第三行是给「终端进程的 PATH 还是安装前旧快照」的情况兜底（见注意事项）：解析不到 `zoxide` 时把 `-InstallDir` 补进本会话 PATH；正常情况（PATH 里已有）直接跳过。带 `-Cmd cd` 时第四行变成 `zoxide init powershell --cmd cd`。写完检查生效的 ExecutionPolicy 是否允许 profile（不允许只打 WARN，不改策略）。
7. **验证**：`zoxide --version`（应为 `zoxide 0.11.0`）；`zoxide init powershell` 必须输出含 `__zoxide` 的脚本（profile 块靠它生效）；检查用户 PATH 是否含安装目录、pwsh 7 profile 里是否有 `zoxide init` 块。

## 日常用法

```powershell
z proj                  # 跳到访问过的、名字最匹配 "proj" 的目录
z code tools            # 多关键词：路径里同时含 code 和 tools 的候选
z                       # 不带参数：交互式从历史里选（zi 也行）
z -                     # 回到上一个目录
z ..                    # 普通 cd 也能用
zoxide query -ls        # 看整个数据库（按 frecency 排序 + 分数）
zoxide add D:\some\dir  # 手动把目录记进数据库
```

## 注意事项

- **要重开终端**：`z` 是 profile 里 `zoxide init powershell` 定义的函数，老窗口没有（在安装前就开着的窗口里重新加载 profile 会报 `The term 'zoxide' is not recognized`，因为那个进程的 PATH 是旧快照；profile 块里已加 PATH 兜底，直接重开窗口或重新加载 profile 即可）。
- **数据库位置**：`%LOCALAPPDATA%\zoxide\db.txt`（0.11.0 起是明文；老版本是 `db.zo`，首次运行自动迁移）；删掉它就清空历史。
- **升级**：再跑一次脚本即可（同版本跳过下载 / 解压，新版本覆盖 `zoxide.exe`）。
- **卸载**：删 `D:\home\zoxide` → 从用户 PATH 去掉这一项 → 删掉 pwsh 7 profile 里 `# >>> zoxide init >>>` … `# <<< zoxide init <<<` 之间的块 → 按需删 `%LOCALAPPDATA%\zoxide`。
- **GitHub 下载需要代理**：同 tmux，本机 curl 直连 release 资产会被重置，脚本默认自动读系统代理（`127.0.0.1:7897`）；换代理用 `-Proxy` 指定，`-NoProxy` 强制直连。

## 手工排查

```powershell
D:\home\zoxide\zoxide.exe --version
(Get-Command zoxide).Source
[Environment]::GetEnvironmentVariable('Path','User')
Select-String -Path "$env:USERPROFILE\Documents\PowerShell\Microsoft.PowerShell_profile.ps1" -Pattern 'zoxide'
Get-Content "$env:USERPROFILE\Documents\PowerShell\Microsoft.PowerShell_profile.ps1" -Tail 10
Get-ChildItem D:\home\tools\auto\logs\zoxide_*.log | Sort-Object LastWriteTime | Select-Object -Last 1 | Get-Content
```
