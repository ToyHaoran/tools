# 本机 Ark / 百炼 CLI 约定

本文件是 AI 执行生成、媒体处理和云资源操作时的本机规则。具体参数以实时 `--help` 为准，不凭记忆猜 flag。

## 路由

- 未点名平台的**图片**：用 arkcli `+gen`，不要让对话模型自行“画”图，也不需要 MCP。
- **视频**：优先用 `bl video generate`，包括未点名平台的请求；不要先试当前套餐不支持的 Ark 视频路径。
- 点名百炼 / DashScope / 通义 / Qwen / 万相：用 `bl`。点名火山方舟 / Ark / 豆包 / Seedream：用 `arkcli`。
- 专项任务可使用已安装的 `arkcli-*`、`bailian-*` 技能；本文件只规定路由、本机环境和易错点。
- 命令需要机读时加 `--format json`（arkcli）或 `--output json`（bl）。PowerShell 使用单行命令，不要照抄 bash 的 `\` 续行。
- 输出目录：百炼成品优先 `D:\home\tools\images`；arkcli `+gen` 默认 `D:\home\tools\generated-images`。给用户文件的绝对路径。

## 安全与失败处理

- 不要整份打印 `~/.bailian/config.json` 或 `~/.arkcli/config.yaml`。日志和脱敏须覆盖 `ark-...`、`sk-spd-...` 等密钥形态。
- 命令失败保留原始错误并如实报告；不要擅自换 API Key、Profile、模型或计费方式，不要重复提交已成功的计费任务。
- 生成成功但下载 / 验收失败时，只排查验收链路，不重新生成。
- arkcli 的 `model_activation_required` 不得通过设置 `ARKCLI_ALLOW_HEADLESS_ACTIVATION`、自动输入 `y` 等方式绕过；把开通页面交给真人。
- 多个 bl 命令尽量串行，避免 OAuth 会话刷新互抢；若出现 `OAuth session file access failed`，先排查并发，再查 token 是否过期。

## 环境

- Windows PowerShell；`arkcli`、`bl` 为 npm 全局命令。
- arkcli 默认 Profile：`agent-plan_cn-beijing_personal`；按量 Platform Profile：`platform_cn-beijing_default`。`+chat` 使用 Profile 默认文本模型；`+gen` 图片建议显式指定模型。
- 当前 Agent Plan 为 personal / small。执行 Ark 视频前先用 `arkcli plans get` 和模型支持列表确认；small / medium 不要照搬 Large / Max 的视频方案。
- bl 默认 Profile 为 `default`，另有 `token-plan`。API Key 与 Console/OpenAPI OAuth 的可用状态以 `bl auth status` 为准，不假设长期有效。
- bl OAuth access token 过期后，Console / OpenAPI 类命令可能报 `OAuth session file access failed`，API Key 类图片、视频命令通常不受影响。确认过期后让真人执行 `bl auth login --oauth`（国际站加 `--console-site international`）；`bl doctor` 不会刷新 token。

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

## 图片生成

arkcli：

```powershell
arkcli +gen --model 'doubao-seedream-5.0-pro' --modality image --save-to 'D:\home\tools\generated-images' --no-open --format json '完整提示词：主体、场景、光线、构图、风格、质感'
```

- `--model` 可省略以沿用 Profile 的图片资源；一次多张用 `--image-count N`，常用 `--size`、`--ratio`、`--optimize-prompt`、`--watermark=false`。
- 只做结构验收：确认 JSON 中 `status` 成功、`local_path` 存在且文件大小 / 尺寸正常。**不要用读图工具把生成图片读回对话**，以免当前 provider 的消息结构触发 400；直接返回绝对路径。

bl 图片（点名百炼或 arkcli 不适用时）：

```powershell
bl image generate --prompt '…' --out-dir 'D:\home\tools\images' --out-prefix image --watermark false --output json
```

- 默认 `qwen-image-3.5`；`--size` 接受比例（如 `16:9`）或像素（如 `2048*2048`），`--n` 最多 6；另有 `edit`、`task`、`translate`。
- `qwen-image-3.5 --async` 返回 task IDs，用 `bl image task --task-id <id> --out-dir <DIR>` 取结果，具体以帮助为准。

## 视频生成与下载

```powershell
bl video generate --model happywan --prompt '…' --ratio 16:9 --resolution 720P --duration 10 --watermark false --async --output json
bl video task get --task-id <id> --base-url <提交返回的 base_url> --config <提交返回的 config> --output json
bl video download --task-id <id> --base-url <提交返回的 base_url> --config <提交返回的 config> --out 'D:\home\tools\images\x.mp4'
```

- HappyWan、Prime 异步任务的查询 / 下载必须沿用提交返回的 `base_url`、`config`，并沿用提交时显式指定的 API Key；其他模型按帮助决定是否需要这些参数，不能一概而论。
- `happywan --duration` 只接受 `-1`（智能时长）或 `2–45` 的整数；省略时使用模型默认值。分辨率和时长范围随模型变化，先查 `bl video generate --help`。
- 中国站 Wan / Happy 系列可能需要分别开通。若提示未开通，将[百炼模型开通页](https://bailian.console.aliyun.com/cn-beijing/settings/model-service-manage)交给真人，不要反复提交。
- 没有可承诺的指定配乐 / 配音参数；部分模型可能自带音轨，但不保证内容。`--dry-run` 只预览请求，不验证开通状态。
- `API_KEY_BASE_URL_SOURCE_MISMATCH` 通常是 API Key 来自 config、base URL 来自 flag 的无害警告；请求仍在执行，不要因此重新提交。
- 没有 ffprobe 时可用 PowerShell 解析 MP4：整数按**大端**读取，不能直接用 `[BitConverter]` 的小端结果；从 `mvhd` 读 timescale / duration，从 `tkhd` 末尾读 16.16 定点宽高，并检查 `avc1` / `mp4a`。

## 其他常用入口

```text
arkcli +chat | +understand | +code-example | models | resources | plans | pricing | usage | billing
       infer endpoint list|get|capability get|start|stop|update|delete | infer batch
       dataset | train finetune | evaluation | custommodel | agent | doctor | auth | docs
       +deploy（普通创建 Endpoint；CI / raw CRUD 才用 infer endpoint create）

bl video edit|ref|retalk|style ; music ; speech ; vision ; omni ; text ; search web
   model list|search|code ; advisor recommend ; knowledge ; memory ; flow-agent ; mcp
   dataset ; finetune ; deploy ; eval ; managed-agent ; sandbox ; batch
   usage ; billing ; benefit ; monitor ; config ; auth status ; doctor ; skill init
```

## 报错速查

- `OAuth session file access failed`：排查并发 bl → 查 `bl auth status` 的过期时间并重新登录 → 最后检查 `%USERPROFILE%\.bailian\oauth\*.json` 的 ACL（当前用户 / SYSTEM / Administrators）。
- `plan_data_plane_unsupported` / `UnsupportedModel`：先查套餐档位、地域和模型支持列表，不要盲目换模型或切后付费。
- Ark 按量 Platform 数据面通常要求 `ep-...`，不能直接传裸模型名。建 Endpoint 前可查 `arkcli infer endpoint capability get --profile platform_cn-beijing_default --model <name> --version <ver> --format json`。
- `model_activation_required`：模型尚未开通且非交互创建被拒，交真人在[方舟开通页](https://console.volcengine.com/ark/region:ark+cn-beijing/openManagement?advancedActiveKey=model)或交互终端处理。
- arkcli 鉴权 / 连通异常用 `arkcli doctor`；升级后用 `arkcli +connect --refresh` 或 `bl skill init` 同步技能。
