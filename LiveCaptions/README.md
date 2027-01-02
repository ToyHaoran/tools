# LiveCaptions 实时字幕翻译器

修改 `src` 下的源码后，在 Windows 上用 PowerShell 运行 `dotnet publish`，即可重新生成 `bin\LiveCaptionsTranslator.exe`。只修改字幕偏好或 API Key 时，无需重新编译。

## 重新生成 EXE

1. 右键单击系统托盘中的实时字幕图标，选择「退出」。仅隐藏字幕窗口会让程序继续运行，可能导致 EXE 被占用。
2. 打开 PowerShell，复制并运行下面整段命令。若项目放在其他目录，修改第一行路径。

```powershell
Set-Location 'D:\home\tools\LiveCaptions'

$dotnet = "$env:TEMP\lct-sdk\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = 'dotnet' }

& $dotnet publish .\LiveCaptionsTranslator.csproj -c Release -r win-x64
if ($LASTEXITCODE -ne 0) { throw '发布失败，请检查上方错误信息。' }

Get-Item .\bin\LiveCaptionsTranslator.exe | Select-Object FullName, LastWriteTime, Length
```

3. 确认发布成功，检查最后输出的文件路径和修改时间。双击 `bin\LiveCaptionsTranslator.exe`，或在同一个 PowerShell 窗口运行以下命令。

```powershell
Start-Process .\bin\LiveCaptionsTranslator.exe
```

项目已在 `LiveCaptionsTranslator.csproj` 中指定单文件发布和输出目录。发布会更新 `bin` 中的 EXE，保留已有的 `setting.json`。**不要在发布前清空 `bin`**，否则会丢失本地设置和密钥。

## 编译和运行环境

- **编译**需要 .NET 8 SDK。上面的命令优先使用本机临时目录中的 SDK，找不到时会调用系统的 `dotnet`。本机已用 SDK 8.0.428 验证。首次发布可能需要联网还原依赖。
- **运行**需要 .NET 8 Desktop Runtime。当前项目采用依赖框架的单文件发布，EXE 不包含运行时。语音识别依赖 Windows 实时字幕，首次使用可按 `Win + Ctrl + L` 完成语言包设置。
- **处理器架构**默认按上面的命令生成 Windows x64 版本。为 Windows ARM64 发布时，将 `win-x64` 改为 `win-arm64`。两种版本使用相同的输出文件名。

## 配置和 API Key

右键单击托盘图标，在「翻译服务」中选择 Google2 等需要密钥的服务，再打开「API 设置」，填写 API Key 并选择「保存并应用」。

设置以明文保存在 EXE 同目录的 `setting.json` 中。仓库已忽略 `bin` 目录、`setting.json` 和 `setting.json.tmp`。分享程序时只发送 EXE，避免把个人配置一起发出。不要将密钥写入源码或 README。

## 常见问题

| 现象 | 处理方法 |
| --- | --- |
| 提示找不到 `dotnet` 或 `No .NET SDKs were found` | 临时目录可能已被清理。安装 [.NET 8 SDK](https://dotnet.microsoft.com/zh-cn/download/dotnet/8.0)，重新打开 PowerShell，用 `dotnet --list-sdks` 确认有 8.0 版本，再重新发布。 |
| 提示无法复制或覆盖 EXE | 从托盘退出程序，用 `Get-Process LiveCaptionsTranslator -ErrorAction SilentlyContinue` 确认进程已结束，再发布。 |
| 编译成功，但找不到新版 EXE | 确认执行了 `publish`。本项目的 `build` 中间产物位于 `obj\build`，发布文件位于 `bin`。 |
| 双击 EXE 提示缺少 Windows Desktop Runtime | 安装与 EXE 架构匹配的 [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/zh-cn/download/dotnet/8.0)。 |
