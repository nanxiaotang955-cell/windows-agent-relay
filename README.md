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

## Mock run output

This output is from a mock run with PowerShell 7.5.4. The router exited with code 0 and printed:

```
mock/mock-001 => finished
```

`_relay/done/mock/mock-001-result.md`:

```
# mock result
agent: mock
workdir: <repo>/mock/mock-001

ping. If you can read this in the done folder for mock, the relay lifecycle works.
```

`_relay/done/mock/mock-001-status.json`:

```json
{
  "id": "mock-001",
  "to": "mock",
  "status": "finished",
  "workdir": "<repo>/mock/mock-001",
  "note": "本机智能体已回复，结果在任务文件夹的 result.md。",
  "updated": "2027-01-01T11:19:56+00:00"
}
```

After the run, the ticket was in `_relay/done/mock/`, and `_relay/inbox/mock/` no longer held it. In the recorded files, `workdir` is the full path of the folder where the run happened. Here it is shown as `<repo>/mock/mock-001`. The `updated` timestamp is from that run.

A command without `-Launch` moves the ticket to `running\` and writes `status.json` with status `ready-to-launch`. A later run still reads only `inbox\`, and leaves that ticket in `running\`. Use `-Launch` on the run that should finish in `done\`. To finish a ticket that is already parked in `running\`, run the router again with both `-Launch` and `-Resume`. `-Resume` only picks up tickets whose `status.json` is `ready-to-launch` or `waiting-for-agent`; it leaves any other ticket in `running\` untouched.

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

不加 `-Launch` 时，任务单停在 `running\`，`status.json` 的状态是 `ready-to-launch`。之后的运行只读 `inbox\`，已经在 `running\` 里的任务单会留在那里。要在 `done\` 里看到结果，用上面带 `-Launch` 的命令。如果任务单已经停在 `running\`，再运行一次并同时加上 `-Launch -Resume`，就会接着做完。`-Resume` 只续跑 `status.json` 为 `ready-to-launch` 或 `waiting-for-agent` 的任务单，其他状态的单子不动。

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

文件名以点开头的任务单（例如 `.hidden-1.json`）也会被处理。在 Linux 和 macOS 的 PowerShell 上，以点开头的文件会被当成隐藏文件，路由列举 `inbox\` 和 `running\` 时把它们一起算上，所以这张单不会一直留在 `inbox\`，也不会只输出「没有新的任务单。」。停在 `running\` 里的这类文件，`-Resume` 也会续跑。

如果任务单的 `id` 本身以点开头（例如 `.dotid`），在 Linux 和 macOS 上，按这个 id 命名的工作文件夹、`done\` 里的结果和状态文件也会被当成隐藏文件。路由会把这类名字前面加上 `visible.`：工作文件夹是 `visible..dotid`，结果是 `visible..dotid-result.md`，状态是 `visible..dotid-status.json`。状态文件里的 `id` 仍是原来的 `.dotid`。如果另一个 id 本身以 `visible.` 开头，也会再加一层前缀，避免和前面这种名字撞在一起。坏 JSON 或不能用的 id 如果文件名以点开头，状态文件同样改成可见的名字。原来就停在以点开头的工作文件夹里的单子，续跑时仍从那个文件夹接着做，写到 `done\` 里的结果和状态用可见的名字。

如果任务单文件自己的名字以点开头，移到 `done\` 之后仍会是隐藏文件，普通列目录看不到它。路由把这类任务单文件改成可见的名字：`.filehidden.json` 在 `done\` 里是 `visible..filehidden.json`。如果另一张任务单的文件名本身以 `visible.` 开头，也会再加一层前缀，避免两张单在 `done\` 里用同一个名字。任务单里的内容不变。坏 JSON 和不能用的 id，只要任务单文件名以点开头，移到 `done\` 时也同样改成可见的名字。

如果任务单不是有效的 JSON，或者内容不是一个 JSON 对象（例如 JSON 数组、数字或空文件），路由不会中断：这张单子被移到 `done\<智能体>\`，旁边写出状态文件，状态为 `failed`，`note` 写明原因，输出一行 `<智能体>/<文件名> => failed`。同一次运行里的其他任务单照常处理。

`id` 会成为工作文件夹名，也会成为结果文件名的一部分，所以它必须是单独的一段文件夹名。如果 `id` 里有 `/`、`\`，或者是 `.`、`..`、绝对路径、盘符路径，路由不会去建这个文件夹：这张单子移到 `done\<智能体>\`，状态记为 `failed`，`note` 写明原因，不会写到智能体目录之外。同一次运行里的其他任务单照常处理。已经停在 `running\` 里的这类单子，续跑时也同样记为 `failed` 并移到 `done\`。

A ticket whose file name starts with a dot, such as `.hidden-1.json`, is processed too. On PowerShell for Linux and macOS a name that starts with a dot counts as hidden, so the router includes hidden files when it lists `inbox\` and `running\`. Such a ticket does not stay in `inbox\` and does not leave the run saying only that there are no new tickets. `-Resume` also picks up a parked ticket whose file name starts with a dot.

If the ticket `id` itself starts with a dot, such as `.dotid`, PowerShell on Linux and macOS also hides the work folder and the result and status files named from that id. The router prefixes those names with `visible.`: the work folder is `visible..dotid`, the result is `visible..dotid-result.md`, and the status is `visible..dotid-status.json`. The `id` stored in the status file stays `.dotid`. An id that already starts with `visible.` gets the prefix too, so it does not share a file with the renamed id.

If the ticket file name itself starts with a dot, the router stores it in `done\` under a visible name: `.filehidden.json` becomes `visible..filehidden.json`. The ticket contents are unchanged.

If a ticket is not valid JSON, or is not a JSON object (for example a JSON array, a number, or an empty file), the router does not stop. That ticket is moved to `done\<agent>\` with status `failed` and a `note` saying why. The other tickets in the same run are still processed.

The ticket `id` becomes the work folder name and part of the result file name, so it must be a single folder name. If the `id` contains `/` or `\`, or is `.`, `..`, an absolute path, or a drive path, the router does not create that folder. The ticket is moved to `done\<agent>\` with status `failed`, and nothing is written outside the agent folder.

## 运行

在 Windows PowerShell 里，于仓库根目录执行：

```powershell
powershell -File .\_relay\bin\route.ps1 -Launch
```

一次运行会查看 `routes.json` 里每个格子的 inbox。单子落在哪个格子，就走哪个分支。只想试 mock 时，只往 `_relay\inbox\mock\` 放任务单。

`finished` 和 `failed` 都会把任务单移到 `done\`。只有工作文件夹里有非空的 `result.md` 时，`done\` 里才会有 `<id>-result.md`。

`status.json` 的字段是 `id`、`to`、`status`、`workdir`、`note`、`updated`。mock 走完时 `status` 为 `finished`，`note` 为「本机智能体已回复，结果在任务文件夹的 result.md。」

如果命令行结束了却没有写出结果，这张单记为 `failed`，`done\` 里的 `note` 除了退出码，还会带上命令写到 stderr 的内容（过长时截断）。不用再去工作文件夹里翻 `run.err.log`。续跑时也是这样。

If a command exits without writing a result, that ticket is marked `failed`. The `note` in `done\` includes the exit code and the text the command wrote to stderr, truncated if it is long, so you do not have to open `run.err.log` in the work folder. Resume does the same.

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

如果这三个命令文件不存在，这张任务单记为 `failed` 并移到 `done\`，`note` 写明找不到哪个命令、查过哪个路径，以及可以先安装它。同一次运行里的其他任务单照常处理。续跑时也是这样。

If one of those three command files is missing, that ticket is marked `failed` and moved to `done\`. The `note` names the missing command and the path that was checked, and says to install it. The other tickets in the same run are still processed. Resume does the same.

DeepSeek 的覆盖文件是示例。只有桌面版凭证格式和命令行不兼容时才需要。复制 `enable-credentials.patch.example.yml` 为 `enable-credentials.patch.yml`，按你自己的提供方填写。不要把密钥写进这个文件。

## 限制与注意

- 只适用于 Windows PowerShell。其他七个格子依赖本机已安装、已登录的对应智能体；仓库不附带这些智能体。
- 路由按文件夹派发任务，不会替智能体完成任务，也不改变智能体本身的能力。
- Windows PowerShell 5.1 读中文脚本需要 UTF-8 BOM。这个模板里的 `.ps1` 已带 BOM。
- 反重力的包装脚本只在调用时读取本机正在运行的服务地址和校验令牌，不把令牌写进仓库或用户环境变量。
- Muse 走的是对接网页 muse.ai 的非官方 muse-cli。每个任务新建一个会话。

## License

MIT. See [LICENSE](LICENSE).
