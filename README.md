# Windows 同名智能体调用模板

同名 bot 只当前台。对某个同名 bot 说的事，写成一张任务单，放进中转站里它自己的格子。本机路由按格子，调用这台 Windows 电脑上同名的本机智能体。结果写回完成区，再由这个同名 bot 把结果回过来。

电脑上的智能体不会变成同名 bot 的大脑。

这是一份可公开的模板。里面没有某台电脑的用户目录、接口地址、密钥和测试单。路径都相对这个仓库，或者从当前用户的应用数据目录查找。

## 目录

```
windows-agent-relay/
  _relay/
    inbox/<智能体>/     新任务单
    running/<智能体>/   已经取走、正在做
    done/<智能体>/      做完，结果在这里
    bin/route.ps1       路由
    routes.json         格子和同名 bot 的对照
  antigravity/run-agentapi.ps1
  deepseek-harness/enable-credentials.patch.example.yml
  examples/ticket.example.json
```

七个格子：`codex`、`antigravity`、`opencode`、`deepseek-harness`、`workbuddy`、`hermes`、`muse`。

每个智能体一个工作文件夹，每个任务再开一个子文件夹：`<智能体>\<任务编号>\`。

## 一张任务单

文件名：任务编号.json。放到 `_relay\inbox\<智能体>\`。

见 `examples/ticket.example.json`。

`to` 必须和所在格子一致，否则路由会跳过这张单。

## 运行

在 Windows PowerShell 里：

```powershell
powershell -File .\_relay\bin\route.ps1 -Launch
```

不加 `-Launch`，路由只把任务登记进任务文件夹，不会真正拉起本机智能体。

路由一次会查看七个格子里所有待处理的单。一次启动可能顺带处理别的格子里的单。单子落在哪个格子，就调哪个本机智能体。

## 七个格子各自调用什么

| 同名 bot | 格子 | 本机命令 |
| --- | --- | --- |
| Codex | codex | `codex exec --skip-git-repo-check -m gpt-6-astra` |
| DeepSeek Harness | deepseek-harness | 桌面自带 `dsh.cmd --profile headless`，可加覆盖文件 |
| OpenCode | opencode | `opencode run` |
| 谷歌反重力 | antigravity | `run-agentapi.ps1 new-conversation`，再从会话记录取回复 |
| WorkBuddy | workbuddy | `codebuddy -p` |
| Hermes | hermes | 桌面运行时 `-z`，并设置 `HERMES_HOME` |
| Muse | muse | `muse-cli` 先新建会话，再 `send --wait 120` |

本机程序的位置因电脑而异，用环境变量指定，不要把个人路径写进仓库：

- `DSH_CMD`：DeepSeek Harness 桌面命令行。不设时，路由在常见位置查找 `dsh.cmd`。
- `HERMES_EXE`：Hermes 桌面运行时。不设时，在当前用户的 Hermes 桌面运行时目录里找。
- `MUSE_CLI`：muse-cli。不设时，先找 PATH，再找当前用户的 Python Scripts。
- `ANTIGRAVITY_AGENTAPI`：反重力的 `agentapi.bat`。不设时，用当前用户目录下的 `.gemini\antigravity\bin\agentapi.bat`。

DeepSeek 的覆盖文件是示例。只有桌面版凭证格式和命令行不兼容时才需要。复制 `enable-credentials.patch.example.yml` 为 `enable-credentials.patch.yml`，按你自己的提供方填写。不要把密钥写进这个文件。

## 注意

- Windows PowerShell 5.1 读中文脚本需要 UTF-8 BOM。这个模板里的 `.ps1` 已带 BOM。
- 反重力的包装脚本只在调用时读取本机正在运行的服务地址和校验令牌，不把令牌写进仓库或用户环境变量。
- Muse 走的是对接网页 muse.ai 的非官方 muse-cli。每个任务新建一个会话。
