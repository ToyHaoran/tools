# 本机 Ark / 百炼 CLI 规则

使用 **PowerShell 7（`pwsh.exe`）**，每条命令写成一行。参数以本机 `--help` 为准。需要 JSON 时，`arkcli` 加 `--format json`，`bl` 加 `--output json`。

## 选择平台

- 用户指定平台时优先遵从。火山方舟、Ark、豆包、Seedream 用 `arkcli`，百炼、DashScope、通义、Qwen、万相用 `bl`。
- 未指定时，图片用 `arkcli +gen`，视频用 `bl video generate`。图片直接调用 CLI，无需 MCP。
- Ark 默认 Profile 为 `agent-plan_cn-beijing_personal`（personal / small）。生成 Ark 视频前用 `arkcli plans get` 和模型支持列表确认套餐支持该模型。
- 百炼默认 Profile 为 `default`。

## 安全与计费

- 不输出完整配置文件。日志和报错中的密钥（含 `ark-...`、`sk-spd-...`）必须脱敏。
- 失败时保留并报告脱敏后的原始错误。未经授权不换 Key、Profile、模型或计费方式。
- 已提交的任务先查状态，避免重复计费。生成成功后若下载或验收失败，只重试失败步骤。
- 模型未开通时请用户在[方舟](https://console.volcengine.com/ark/region:ark+cn-beijing/openManagement?advancedActiveKey=model)或[百炼](https://bailian.console.aliyun.com/cn-beijing/settings/model-service-manage)手动开通。遇到 `model_activation_required` 禁止自动确认或绕过授权。

## 必带归属变量

arkcli 每条业务命令都带：

```powershell
$env:ARKCLI_NO_UPDATE_NOTIFIER='1'; $env:ARKCLI_CALLER_TYPE='ai_agent'; $env:ARKCLI_CALLER_NAME='cline'; $env:ARKCLI_SKILL_NAME='arkcli-gen'; arkcli ...
```

bl 每条业务命令都带，并在结束后清理：

```powershell
$env:BAILIAN_CALLER_TYPE='agent'; $env:BAILIAN_CALLER_NAME='cline'; $env:BAILIAN_SKILL_NAME='bailian-gen'; $env:BAILIAN_SKILL_VERSION='2.33.0'; bl ...; $code=$LASTEXITCODE; Remove-Item Env:BAILIAN_CALLER_TYPE,Env:BAILIAN_CALLER_NAME,Env:BAILIAN_SKILL_NAME,Env:BAILIAN_SKILL_VERSION -ErrorAction SilentlyContinue; if ($code -ne 0) { exit $code }
```

脚本、模板、定时任务改用 `BAILIAN_CALLER_TYPE='script'`，不写 `BAILIAN_SKILL_*`。给真人的命令、`--help`、`--version` 不带这些变量；升级 bl 后同步版本号或按技能约定调整。

## 生成与交付

以下示例省略归属变量，执行时按上节补齐。交付时返回文件绝对路径。

### 图片

```powershell
arkcli +gen --model doubao-seedream-5.0-pro --modality image --save-to 'D:\home\tools\generated-images' --no-open --format json '完整提示词'
bl image generate --prompt '完整提示词' --out-dir 'D:\home\tools\images' --out-prefix image --watermark false --output json
```

- Ark 多图用 `--image-count N`。仅检查 JSON 的 `status`、`local_path`、文件大小和尺寸，不将生成图片读回对话，以免触发 400。
- 百炼默认 `qwen-image-3.5`，`--n` 最多 6。异步结果用 `bl image task --task-id <id> --out-dir <DIR>` 获取。

### 百炼视频

```powershell
bl video generate --model happywan --prompt '完整提示词' --ratio 16:9 --resolution 720P --duration 10 --watermark false --async --output json
bl video task get --task-id $id --base-url $baseUrl --config $config --output json
bl video download --task-id $id --base-url $baseUrl --config $config --out 'D:\home\tools\images\x.mp4'
```

- HappyWan、Prime 查询和下载时，`$id`、`$baseUrl`、`$config` 取自提交结果。其他模型查帮助。
- HappyWan 时长可省略，或填 `-1`（智能）或 2–45 的整数秒。不要承诺指定配乐或配音。`--dry-run` 不能验证开通状态。

## 排错与部署

- `plan_data_plane_unsupported` 或 `UnsupportedModel` 先查套餐、地域和模型支持列表。Ark 连接异常用 `arkcli doctor`。
- Ark 按量 Profile `platform_cn-beijing_default` 的数据面通常需要 `ep-...`。创建 Endpoint 前用 `arkcli infer endpoint capability get` 查能力，常规创建用 `arkcli +deploy`。
