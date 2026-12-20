# Miniconda 一键安装脚本

位置：`D:\home\tools\python\`

| 文件                      | 说明                                                                                                |
| ------------------------- | --------------------------------------------------------------------------------------------------- |
| `install_miniconda.ps1` | 主脚本（下载 → 静默安装 → 建环境 → 设为默认 → 验证），**幂等**，可重复运行                |
| `install_miniconda.cmd` | 双击入口（自动以 `-ExecutionPolicy Bypass` 调起 ps1，结束会 pause）                               |
| `logs\`                 | 每次运行的日志（`install_yyyyMMdd_HHmmss.log`）；`-DryRun` 只打印到控制台，不改动系统也不写日志 |
| `requirements.txt`      | 常用第三方包清单（pandas、duckdb、copyparty 等），`pip install -r` 一键安装，见下文「常用第三方包」 |

## 快速开始

双击 `install_miniconda.cmd`，或在 PowerShell 中：

```powershell
powershell -ExecutionPolicy Bypass -File D:\home\tools\python\install_miniconda.ps1
```

先看它要做什么（不改动系统）：

```powershell
powershell -ExecutionPolicy Bypass -File D:\home\tools\python\install_miniconda.ps1 -DryRun
```

## 常用第三方包

环境装好后，常用包都在 `D:\home\tools\python\requirements.txt` 里（按用途分组、带注释），装到当前激活的 conda 环境（默认 `tools`）：

```powershell
pip install -r D:\home\tools\python\requirements.txt        # 安装（已装的自动跳过）
pip install -U -r D:\home\tools\python\requirements.txt     # 全部升级到最新
pip freeze > D:\home\tools\python\requirements.lock.txt     # 导出当前环境完整快照（含间接依赖）
```

若默认环境不是 `tools`，先 `conda activate tools`（或用 `D:\home\miniconda3\envs\tools\python.exe -m pip install -r ...`）。

清单内容：

| 分组         | 包                                                                   |
| ------------ | -------------------------------------------------------------------- |
| 数据处理     | `pandas` `numpy` `duckdb` `pyarrow` `openpyxl` `xlsxwriter`          |
| 网络 / 抓取  | `requests` `httpx` `beautifulsoup4` `lxml`                           |
| 文件服务/Web | `copyparty` `flask` `fastapi` `uvicorn`                              |
| 命令行工具   | `rich` `tqdm` `click` `pyyaml` `python-dotenv`                       |
| 图像/可视化  | `pillow` `matplotlib`                                                |
| 交互 / 开发  | `ipython` `pytest`                                                   |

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
5. **设为默认环境**：
   - `conda config --set auto_activate false`（不自动激活 base）；
   - `conda init powershell` 写入钩子到 `Documents\WindowsPowerShell\profile.ps1`（装了 pwsh 时同时 `conda init pwsh`）；
   - 在 `Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1` 追加自动激活块（`try { conda activate <Env> } catch { }`），用标记行 `# >>> default conda env: <Env> >>>` / `# <<< ... <<<` 包裹，重复运行只替换不叠加；
   - 若当前用户执行策略是 `Undefined/Restricted/AllSigned`，设为 `RemoteSigned`，否则 profile 根本不会被加载；
   - **用户 PATH 前置**：`<env>`、`<env>\Scripts`、`<env>\Library\bin`、`<base>\condabin`（直接读写注册表 `HKCU\Environment\Path`，保留 `REG_EXPAND_SZ`，并广播 `WM_SETTINGCHANGE` 让新开的终端/资源管理器生效）。
6. **验证**：输出环境 `python -V`、`pip --version`、检查 PATH 是否含环境目录、检查 profile 自动激活块是否存在。

## 重要注意事项

**不要把 conda 钩子写进 cmd 的 AutoRun**（`HKCU\Software\Microsoft\Command Processor\AutoRun`）。它会对**每一次** `cmd /c ...` 调用生效，和各类工具链的 shell 探测叠加会造成进程风暴。脚本会主动清理包含 `conda` 的 AutoRun；cmd 里靠 PATH 就能拿到正确的 `python`，需要 conda 变量时手动 `conda activate <Env>`。

运行完要**重开终端 / 重启 IDE** 才会加载新的 PATH 与 profile。

非管理员权限即可（JustMe 安装 + 用户级 PATH）。

环境创建/安装包下载需要联网；国内网络慢时可换 `-InstallerUrl` 镜像。若创建环境时下载慢，可先配置 conda 镜像源（本脚本不自动改 condarc）。

## 手工排查

```powershell
D:\home\miniconda3\Scripts\conda.exe env list        # 环境列表
D:\home\miniconda3\Scripts\conda.exe info --base     # base 路径
Get-Content "$env:USERPROFILE\Documents\WindowsPowerShell\profile.ps1"
Get-Content "$env:USERPROFILE\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1"
[Environment]::GetEnvironmentVariable('Path','User')
```
