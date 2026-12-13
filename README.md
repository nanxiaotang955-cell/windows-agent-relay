# windows-agent-relay

**用文件夹给 Windows 上的多个本机 AI 智能体派活。** 把一张 JSON 任务单放进某个智能体的 `inbox` 文件夹，运行一次 PowerShell 路由脚本，再到 `done` 文件夹读结果。

Folder-based relay for multiple local AI agents on Windows. Drop a JSON ticket into an agent's inbox folder, run one PowerShell router, and read the result from `done/`.

**适合谁：** 在一台 Windows 电脑上装了多个命令行 AI 智能体（Codex、OpenCode、DeepSeek Harness、Antigravity、WorkBuddy、Hermes、Muse），想用同一种方式给它们派任务、收结果的人。

**先试什么：** 仓库自带 `mock` 格子。它走的是和其他格子相同的 inbox → running → done 路径，结果由路由脚本自己写入，所以不用安装任何智能体，克隆下来就能跑通一遍。

本仓库不含任何电脑的用户目录、接口地址、密钥或测试单。路径都相对这个仓库，或从当前用户的应用数据目录查找。

## Try the mock agent

From the repo root in Windows PowerShell:

```powershell
Copy-Item .\examples\ticket.mock.json .\_relay\inbox\mock\mock-001.json
powershell -File .\_relay\bin\route.ps1 -Launch
Get-Content .\_relay\done\mock\mock-001-result.md -Encoding UTF8
```

That run does four things:

1. Reads `_relay\inbox\mock\mock-001.json`. The ticket `id` is `mock-001` and `to` is `mock`.
2. Moves the ticket to `_relay\running\mock\` and creates the work folder `mock\mock-001\` at the repo root, with `task.md` inside it.
3. With `-Launch`, the mock branch in `route.ps1` writes `result.md` in that work folder. The file contains the heading `mock result`, the line `agent: mock`, the work folder path, and the ticket's `task` text. The same text is written to `run.log`.
4. Because `result.md` is non-empty, the status is `finished`. The router moves the ticket to `_relay\done\mock\` and copies the result to `_relay\done\mock\mock-001-result.md`. `_relay\done\mock\mock-001-status.json` is written beside it.

The result file name is the ticket `id`. This example's file is `mock-001-result.md`.

When the command returns, the ticket is in `done\`. During the run it was moved through `running\`. The router prints `mock/mock-001 => finished`.

A command without `-Launch` moves the ticket to `running\` and writes `status.json` with status `ready-to-launch`. A later run still reads only `inbox\`, and leaves that ticket in `running\`. Use `-Launch` on the run that should finish in `done\`.

The `.ps1` files are UTF-8 with a BOM so Windows PowerShell 5.1 reads the Chinese text in them. If PowerShell refuses a script extracted from a downloaded zip, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\_relay\bin\route.ps1 -Launch
```

## 先跑通 mock

在仓库根目录打开 Windows PowerShell，执行：

```powershell
Copy-Item .\examples\ticket.mock.json .\_relay\inbox\mock\mock-001.json
powershell -File .\_relay\bin\route.ps1 -Launch
Get-Content .\_relay\done\mock\mock-001-result.md -Encoding UTF8
```

1. 路由读取 `_relay\inbox\mock\mock-001.json`。`id` 为 `mock-001`，`to` 为 `mock`。
2. 任务单被移到 `_relay\running\mock\`。仓库根下的工作文件夹是 `mock\mock-001\`，里面有 `task.md`。
3. 加上 `-Launch` 后，`route.ps1` 里的 mock 分支把 `result.md` 写进这个工作文件夹。内容有标题 `mock result`、一行 `agent: mock`、工作文件夹路径，以及任务单里的 `task`。同样的文字也写入 `run.log`。
4. `result.md` 非空，状态为 `finished`。任务单再移到 `_relay\done\mock\`，结果复制为 `_relay\done\mock\mock-001-result.md`，旁边还有 `mock-001-status.json`。

结果文件名是任务单的 `id`。这个示例是 `mock-001-result.md`。

命令返回时，任务单在 `done\`。同一次运行里它经过了 `running\`。路由打印 `mock/mock-001 => finished`。

不加 `-Launch` 时，任务单停在 `running\`，`status.json` 的状态是 `ready-to-launch`。之后的运行只读 `inbox\`，已经在 `running\` 里的任务单会留在那里。要在 `done\` 里看到结果，用上面带 `-Launch` 的命令。

从 GitHub 下载的 ZIP 解压后，若 PowerShell 拒绝执行脚本，改用：

```powershell
powershell -ExecutionPolicy Bypass -File .\_relay\bin\route.ps1 -Launch
```

## 目录

```
windows-agent-relay/
  _relay/
    inbox/<智能体>/     新任务单
    running/<智能体>/   已经取走、正在做
    done/<智能体>/      做完。任务单、<id>-result.md、<id>-status.json
    bin/route.ps1       路由
    routes.json         格子对照表
  <智能体>/<任务编号>/  工作文件夹：task.md、result.md、status.json、run.log、run.err.log
  antigravity/run-agentapi.ps1
  deepseek-harness/enable-credentials.patch.example.yml
  examples/ticket.example.json
  examples/ticket.mock.json
  LICENSE
```

八个格子：`mock`、`codex`、`deepseek-harness`、`opencode`、`antigravity`、`workbuddy`、`hermes`、`muse`。`mock` 的结果由路由写入。其余七个格子调用本机已安装的对应智能体，需要你先装好那个智能体。

`inbox` 和 `running` 里的 json，以及 `done` 里除 `.gitkeep` 以外的文件，写在 `.gitignore` 里。运行产物留在本机。

## 一张任务单

文件名一般用 `<id>.json`，放到 `_relay\inbox\<智能体>\`。

`examples/ticket.mock.json`：

```json
{
  "id": "mock-001",
  "to": "mock",
  "from": "Demo",
  "task": "ping. If you can read this in the done folder for mock, the relay lifecycle works.",
  "created": "2026-12-13T18:00:00+08:00"
}
```

路由使用 `id`、`to` 和 `task`。`id` 为空时，用文件名（去掉 `.json`）当作编号。`from` 和 `created` 留在任务单文件里。

`to` 有内容时必须和所在格子一致，否则路由打印 `SKIP`，任务单留在 inbox。`examples/ticket.example.json` 是一张发给 `codex` 的示例单。

## 运行

在 Windows PowerShell 里，于仓库根目录执行：

```powershell
powershell -File .\_relay\bin\route.ps1 -Launch
```

一次运行会查看 `routes.json` 里每个格子的 inbox。单子落在哪个格子，就走哪个分支。只想试 mock 时，只往 `_relay\inbox\mock\` 放任务单。

`finished` 和 `failed` 都会把任务单移到 `done\`。只有工作文件夹里有非空的 `result.md` 时，`done\` 里才会有 `<id>-result.md`。

`status.json` 的字段是 `id`、`to`、`status`、`workdir`、`note`、`updated`。mock 走完时 `status` 为 `finished`，`note` 为「本机智能体已回复，结果在任务文件夹的 result.md。」

## 格子和本机命令

下表是 `-Launch` 时 `route.ps1` 实际执行的命令。

| 智能体 | 格子 | 命令 |
| --- | --- | --- |
| Mock | mock | 路由内部执行。根据任务单的 `task` 写 `result.md`。 |
| Codex | codex | `%APPDATA%\npm\codex.cmd exec --skip-git-repo-check -m gpt-6-astra -C <workdir> -o <workdir>\result.md <task>` |
| DeepSeek Harness | deepseek-harness | `dsh.cmd --profile headless`，若仓库里有 `deepseek-harness\enable-credentials.patch.yml` 则加上 `--patch` 指向该文件，最后附上任务正文 |
| OpenCode | opencode | `%APPDATA%\npm\opencode.cmd run <task>` |
| 谷歌反重力 | antigravity | `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -File antigravity\run-agentapi.ps1 new-conversation <task>`，再从该会话记录取回复 |
| WorkBuddy | workbuddy | `%APPDATA%\npm\codebuddy.cmd -p <task>` |
| Hermes | hermes | Hermes 桌面运行时 `-z <task>`，并设置 `HERMES_HOME` |
| Muse | muse | `muse-cli session-start --title relay-<id>`，再 `send <task> --thread <session> --wait 120` |

Codex 如果没有写出 `result.md`，而标准输出里有内容，路由把标准输出写入 `result.md`。OpenCode、DeepSeek Harness、WorkBuddy、Hermes 在标准输出有内容时，把标准输出写入 `result.md`。Muse 优先写返回 JSON 里的 `reply.text`，否则写标准输出。

本机程序的位置用环境变量指定，不要把个人路径写进仓库：

- `DSH_CMD`：DeepSeek Harness 的 `dsh.cmd`。未设置时先在 PATH 里找 `dsh.cmd`，再找仓库里的 `deepseek-harness\dsh.cmd`。
- `HERMES_EXE`：Hermes 桌面运行时。未设置时，在 `%APPDATA%\cn.org.hermesagent.desktop\runtime\versions` 下按修改时间取最新的 `hermes-agent-cn-runtime-win32-x64.exe`。
- `HERMES_HOME`：Hermes 主目录。未设置时用 `%APPDATA%\cn.org.hermesagent.desktop\runtime\hermes-home`。
- `MUSE_CLI`：muse-cli。未设置时先找 PATH 里的 `muse-cli.exe` 或 `muse-cli`，再在 `%APPDATA%\Python` 下按修改时间取最新的 `muse-cli.exe`。
- `ANTIGRAVITY_AGENTAPI`：反重力的 `agentapi.bat`。未设置时用 `%USERPROFILE%\.gemini\antigravity\bin\agentapi.bat`。

Codex、OpenCode、WorkBuddy 从 `%APPDATA%\npm` 启动，对应 `codex.cmd`、`opencode.cmd`、`codebuddy.cmd`。

DeepSeek 的覆盖文件是示例。只有桌面版凭证格式和命令行不兼容时才需要。复制 `enable-credentials.patch.example.yml` 为 `enable-credentials.patch.yml`，按你自己的提供方填写。不要把密钥写进这个文件。

## 限制与注意

- 只适用于 Windows PowerShell。其他七个格子依赖本机已安装、已登录的对应智能体；仓库不附带这些智能体。
- 路由按文件夹派发任务，不会替智能体完成任务，也不改变智能体本身的能力。
- Windows PowerShell 5.1 读中文脚本需要 UTF-8 BOM。这个模板里的 `.ps1` 已带 BOM。
- 反重力的包装脚本只在调用时读取本机正在运行的服务地址和校验令牌，不把令牌写进仓库或用户环境变量。
- Muse 走的是对接网页 muse.ai 的非官方 muse-cli。每个任务新建一个会话。

## License

MIT. See [LICENSE](LICENSE).
