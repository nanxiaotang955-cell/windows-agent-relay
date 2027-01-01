param(
  [switch]$Launch,
  [switch]$Resume
)

$ErrorActionPreference = 'Stop'
$relay = Split-Path -Parent $PSScriptRoot
$agentsRoot = Split-Path -Parent $relay
$routes = Get-Content -Raw -Encoding UTF8 (Join-Path $relay 'routes.json') | ConvertFrom-Json
$utf8 = New-Object System.Text.UTF8Encoding $false

function Write-Utf8([string]$Path, [string]$Text) {
  [System.IO.File]::WriteAllText($Path, $Text, $utf8)
}

function Quote-Arg([string]$Value) {
  if ($null -eq $Value) { return '""' }
  if ($Value -notmatch '[\s"&<>|^()]') { return $Value }
  return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Invoke-Captured {
  param(
    [Parameter(Mandatory = $true)][string]$FilePath,
    [string[]]$ArgumentList = @(),
    [Parameter(Mandatory = $true)][string]$WorkDir,
    [Parameter(Mandatory = $true)][string]$StdoutPath,
    [Parameter(Mandatory = $true)][string]$StderrPath,
    [hashtable]$ExtraEnv = @{},
    [int]$TimeoutSec = 180
  )

  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $isCmd = $FilePath -match '\.(cmd|bat)$'
  if ($isCmd) {
    $psi.FileName = $env:ComSpec
    $inner = (Quote-Arg $FilePath)
    foreach ($a in $ArgumentList) { $inner += ' ' + (Quote-Arg $a) }
    $psi.Arguments = '/d /s /c "' + $inner + '"'
  } else {
    $psi.FileName = $FilePath
    $parts = @()
    foreach ($a in $ArgumentList) { $parts += (Quote-Arg $a) }
    $psi.Arguments = ($parts -join ' ')
  }
  $psi.WorkingDirectory = $WorkDir
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
  foreach ($k in $ExtraEnv.Keys) {
    $psi.EnvironmentVariables[$k] = [string]$ExtraEnv[$k]
  }

  $p = New-Object System.Diagnostics.Process
  $p.StartInfo = $psi
  [void]$p.Start()
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  if (-not $p.WaitForExit($TimeoutSec * 1000)) {
    try { $p.Kill() } catch {}
    throw "超时 ${TimeoutSec}s：$FilePath"
  }
  $stdout = $outTask.Result
  $stderr = $errTask.Result
  [System.IO.File]::WriteAllText($StdoutPath, $stdout, $utf8)
  [System.IO.File]::WriteAllText($StderrPath, $stderr, $utf8)
  return [pscustomobject]@{
    ExitCode = $p.ExitCode
    Stdout = $stdout
    Stderr = $stderr
  }
}

function Get-AntigravityReply([string]$ConversationId, [int]$TimeoutSec = 150) {
  $log = Join-Path $env:USERPROFILE ".gemini\antigravity\brain\$ConversationId\.system_generated\logs\transcript.jsonl"
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  do {
    if (Test-Path $log) {
      $reply = $null
      Get-Content -LiteralPath $log -Encoding UTF8 | ForEach-Object {
        try {
          $o = $_ | ConvertFrom-Json
          if ($o.type -eq 'PLANNER_RESPONSE' -and $o.status -eq 'DONE' -and $o.content) {
            $reply = [string]$o.content
          }
        } catch {}
      }
      if ($reply) { return $reply }
    }
    Start-Sleep -Seconds 2
  } while ((Get-Date) -lt $deadline)
  return $null
}

function Find-Dsh {
  if ($env:DSH_CMD) { return $env:DSH_CMD }
  $cmd = Get-Command dsh.cmd -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $local = Join-Path $agentsRoot 'deepseek-harness\dsh.cmd'
  if (Test-Path -LiteralPath $local) { return $local }
  throw '找不到 DeepSeek Harness 命令行。请设置环境变量 DSH_CMD。'
}

function Find-Hermes {
  if ($env:HERMES_EXE) { return $env:HERMES_EXE }
  if (-not $env:APPDATA) {
    throw '找不到 Hermes 桌面运行时。请设置环境变量 HERMES_EXE。'
  }
  $versions = Join-Path $env:APPDATA 'cn.org.hermesagent.desktop\runtime\versions'
  if (Test-Path $versions) {
    $found = Get-ChildItem $versions -Recurse -Filter 'hermes-agent-cn-runtime-win32-x64.exe' -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending |
      Select-Object -First 1
    if ($found) { return $found.FullName }
  }
  throw '找不到 Hermes 桌面运行时。请设置环境变量 HERMES_EXE。'
}

function Find-Muse {
  if ($env:MUSE_CLI) { return $env:MUSE_CLI }
  $cmd = Get-Command muse-cli.exe -ErrorAction SilentlyContinue
  if (-not $cmd) { $cmd = Get-Command muse-cli -ErrorAction SilentlyContinue }
  if ($cmd) { return $cmd.Source }
  if ($env:APPDATA) {
    $scripts = Join-Path $env:APPDATA 'Python'
    if (Test-Path $scripts) {
      $found = Get-ChildItem $scripts -Recurse -Filter 'muse-cli.exe' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
      if ($found) { return $found.FullName }
    }
  }
  throw '找不到 muse-cli。请设置环境变量 MUSE_CLI。'
}

function Get-NpmCommandPath([string]$FileName) {
  if (-not $env:APPDATA) { return $null }
  return Join-Path (Join-Path $env:APPDATA 'npm') $FileName
}

function Assert-NpmCommand([string]$Label, [string]$FileName) {
  $cmdPath = Get-NpmCommandPath $FileName
  if (-not $cmdPath -or -not (Test-Path -LiteralPath $cmdPath)) {
    $shown = '%APPDATA%\npm\' + $FileName
    if ($cmdPath) { $shown = $cmdPath }
    throw "找不到 $Label 命令行：$shown。请先安装 $Label，或确认该文件存在。"
  }
  return $cmdPath
}

function Format-NoResultNote {
  param(
    [string]$Prefix = '',
    $Run
  )
  $exitCode = $null
  if ($Run) { $exitCode = $Run.ExitCode }
  if ($null -ne $exitCode -and $exitCode -ne 0) {
    $note = "${Prefix}命令行退出码 $exitCode，没有写出结果。"
  } else {
    $note = "${Prefix}命令行结束了，但没有拿到回复。"
  }
  $err = ''
  if ($Run -and $null -ne $Run.Stderr) { $err = [string]$Run.Stderr }
  $err = $err.Trim()
  if ($err) {
    $flat = ($err -replace '\s+', ' ').Trim()
    if ($flat.Length -gt 400) { $flat = $flat.Substring(0, 400) + '…' }
    $note = $note + " stderr: $flat"
  }
  return $note
}

function Get-VisibleName([string]$Name) {
  # On Linux and macOS, a file or folder whose name starts with a dot is hidden.
  # Prefix those names with visible. Names that already start with visible. are
  # prefixed too, so two different ids cannot share one output name.
  if ([string]::IsNullOrEmpty($Name)) { return $Name }
  if ($Name.StartsWith('.') -or $Name.StartsWith('visible.')) {
    return 'visible.' + $Name
  }
  return $Name
}

function Resolve-TicketWorkDir([string]$AgentRoot, [string]$Id) {
  $stem = Get-VisibleName $Id
  $visible = Join-Path $AgentRoot $stem
  if ($stem -eq $Id) { return $visible }
  $legacy = Join-Path $AgentRoot $Id
  $visibleStatus = Join-Path $visible 'status.json'
  $legacyStatus = Join-Path $legacy 'status.json'
  if (-not (Test-Path -LiteralPath $visibleStatus) -and (Test-Path -LiteralPath $legacyStatus)) {
    return $legacy
  }
  return $visible
}

function Test-SafeTicketId([string]$Id) {
  if ([string]::IsNullOrWhiteSpace($Id)) { return $false }
  if ($Id -eq '.' -or $Id -eq '..') { return $false }
  if ($Id.IndexOfAny([char[]]@([char]'/', [char]'\', [char]':', [char]'*', [char]'?', [char]'"', [char]'<', [char]'>', [char]'|')) -ge 0) { return $false }
  foreach ($ch in $Id.ToCharArray()) {
    if ([int]$ch -lt 32) { return $false }
  }
  if ($Id.EndsWith('.') -or $Id.EndsWith(' ')) { return $false }
  $stem = ($Id -split '\.')[0]
  $reserved = @('CON','PRN','AUX','NUL','COM1','COM2','COM3','COM4','COM5','COM6','COM7','COM8','COM9','LPT1','LPT2','LPT3','LPT4','LPT5','LPT6','LPT7','LPT8','LPT9')
  if ($reserved -contains $stem.ToUpperInvariant()) { return $false }
  return $true
}

function Read-TicketObject([string]$TicketPath) {
  $rawTicket = Get-Content -Raw -Encoding UTF8 -LiteralPath $TicketPath
  if ($null -eq $rawTicket -or -not $rawTicket.Trim()) {
    throw '任务单不是一个 JSON 对象。/ Ticket is not a JSON object.'
  }
  if (-not $rawTicket.TrimStart().StartsWith('{')) {
    throw '任务单不是一个 JSON 对象。/ Ticket is not a JSON object.'
  }
  $ticket = $rawTicket | ConvertFrom-Json -ErrorAction Stop
  if ($null -eq $ticket -or $ticket -is [System.Array] -or $ticket -isnot [System.Management.Automation.PSCustomObject]) {
    throw '任务单不是一个 JSON 对象。/ Ticket is not a JSON object.'
  }
  return $ticket
}

function Move-FailedTicket {
  param(
    [string]$Agent,
    [string]$TicketPath,
    [string]$TicketName,
    [string]$Id,
    [string]$Note
  )
  $safeName = [IO.Path]::GetFileNameWithoutExtension($TicketName)
  $statusStem = Get-VisibleName $safeName
  $doneDir = Join-Path $relay "done\$Agent"
  New-Item -ItemType Directory -Force -Path $doneDir | Out-Null
  Move-Item -Force -LiteralPath $TicketPath -Destination (Join-Path $doneDir (Get-VisibleName $TicketName))
  $badStatus = [ordered]@{
    id = $Id
    to = $Agent
    status = 'failed'
    workdir = $null
    note = $Note
    updated = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
  }
  Write-Utf8 (Join-Path $doneDir "$statusStem-status.json") ($badStatus | ConvertTo-Json)
  return "$Agent/$safeName => failed"
}

function Invoke-Agent {
  param(
    [string]$Agent,
    [string]$TaskText,
    [string]$WorkDir,
    [string]$ResultFile
  )

  $stdoutPath = Join-Path $WorkDir 'run.log'
  $stderrPath = Join-Path $WorkDir 'run.err.log'

  switch ($Agent) {
    'codex' {
      $codexCmd = Assert-NpmCommand 'Codex' 'codex.cmd'
      $r = Invoke-Captured -FilePath $codexCmd -ArgumentList @(
        'exec', '--skip-git-repo-check', '-m', 'gpt-6-astra', '-C', $WorkDir, '-o', $ResultFile, $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if (-not (Test-Path -LiteralPath $ResultFile) -and $r.Stdout.Trim()) {
        Write-Utf8 $ResultFile $r.Stdout.Trim()
      }
      return $r
    }
    'opencode' {
      $opencodeCmd = Assert-NpmCommand 'OpenCode' 'opencode.cmd'
      $r = Invoke-Captured -FilePath $opencodeCmd -ArgumentList @(
        'run', $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'deepseek-harness' {
      $dsh = Find-Dsh
      $patch = Join-Path $agentsRoot 'deepseek-harness\enable-credentials.patch.yml'
      $dshArgs = @('--profile', 'headless')
      if (Test-Path -LiteralPath $patch) { $dshArgs += @('--patch', $patch) }
      $dshArgs += $TaskText
      $r = Invoke-Captured -FilePath $dsh -ArgumentList $dshArgs -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'workbuddy' {
      $workbuddyCmd = Assert-NpmCommand 'WorkBuddy' 'codebuddy.cmd'
      $r = Invoke-Captured -FilePath $workbuddyCmd -ArgumentList @(
        '-p', $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'hermes' {
      $hermes = Find-Hermes
      $hermesHome = $env:HERMES_HOME
      if (-not $hermesHome) {
        if (-not $env:APPDATA) { throw '找不到 Hermes 主目录。请设置环境变量 HERMES_HOME。' }
        $hermesHome = Join-Path $env:APPDATA 'cn.org.hermesagent.desktop\runtime\hermes-home'
      }
      $r = Invoke-Captured -FilePath $hermes -ArgumentList @(
        '-z', $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -ExtraEnv @{ HERMES_HOME = $hermesHome } -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'antigravity' {
      $wrapper = Join-Path $agentsRoot 'antigravity\run-agentapi.ps1'
      $r = Invoke-Captured -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList @(
        '-NoProfile', '-File', $wrapper, 'new-conversation', $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 120
      $cid = $null
      try {
        $json = $r.Stdout | ConvertFrom-Json
        $cid = [string]$json.response.newConversation.conversationId
      } catch {}
      if (-not $cid -and $r.Stdout -match '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})') {
        $cid = $Matches[1]
      }
      if (-not $cid) { throw '反重力没有返回会话编号' }
      $reply = Get-AntigravityReply -ConversationId $cid -TimeoutSec 150
      if (-not $reply) { throw "反重力会话 $cid 在等待时间内没有回复" }
      Write-Utf8 $ResultFile $reply
      return $r
    }
    'muse' {
      $muse = Find-Muse
      $envMap = @{ PYTHONUTF8 = '1'; PYTHONIOENCODING = 'utf-8' }
      $title = 'relay-' + (Split-Path $WorkDir -Leaf)
      $start = Invoke-Captured -FilePath $muse -ArgumentList @(
        'session-start', '--title', $title
      ) -WorkDir $WorkDir -StdoutPath (Join-Path $WorkDir 'session-start.log') -StderrPath (Join-Path $WorkDir 'session-start.err.log') -ExtraEnv $envMap -TimeoutSec 60
      $sid = $null
      try {
        $sj = $start.Stdout | ConvertFrom-Json
        $sid = [string]$sj.session_id
      } catch {}
      if (-not $sid) { throw 'Muse 没有新建会话' }
      $r = Invoke-Captured -FilePath $muse -ArgumentList @(
        'send', $TaskText, '--thread', $sid, '--wait', '120'
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -ExtraEnv $envMap -TimeoutSec 180
      $reply = $null
      try {
        $mj = $r.Stdout | ConvertFrom-Json
        $reply = [string]$mj.reply.text
      } catch {}
      if ($reply) { Write-Utf8 $ResultFile $reply } elseif ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'mock' {
      $text = "# mock result`r`nagent: mock`r`nworkdir: $WorkDir`r`n`r`n$TaskText`r`n"
      Write-Utf8 $ResultFile $text
      Write-Utf8 $stdoutPath $text
      Write-Utf8 $stderrPath ''
      return [pscustomobject]@{ ExitCode = 0; Stdout = $text; Stderr = '' }
    }
    default {
      throw "未知智能体 $Agent"
    }
  }
}

function Invoke-TicketLaunch {
  param(
    [string]$Agent,
    $Cfg,
    [string]$TaskText,
    [string]$WorkDir,
    [string]$Prefix = ''
  )
  $resultFile = Join-Path $WorkDir 'result.md'
  $status = 'failed'
  $note = ''
  if ($Cfg.mode -eq 'cli') {
    try {
      if (Test-Path -LiteralPath $resultFile) { Remove-Item -LiteralPath $resultFile -Force }
      $run = Invoke-Agent -Agent $Agent -TaskText $TaskText -WorkDir $WorkDir -ResultFile $resultFile
      if ((Test-Path -LiteralPath $resultFile) -and ((Get-Item -LiteralPath $resultFile).Length -gt 0)) {
        $status = 'finished'
        if ($Prefix) {
          $note = $Prefix + '本机智能体已回复，结果在任务文件夹的 result.md。'
        } else {
          $note = '本机智能体已回复，结果在任务文件夹的 result.md。'
        }
      } else {
        $status = 'failed'
        $note = Format-NoResultNote -Prefix $Prefix -Run $run
      }
    } catch {
      $status = 'failed'
      $note = $Prefix + $_.Exception.Message
    }
  }
  return [pscustomobject]@{ Status = $status; Note = $note; ResultFile = $resultFile }
}

function Write-TicketStatus {
  param(
    [string]$Id,
    [string]$Agent,
    [string]$Status,
    [string]$WorkDir,
    [string]$Note
  )
  $statusObj = [ordered]@{
    id = $Id
    to = $Agent
    status = $Status
    workdir = $WorkDir
    note = $Note
    updated = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
  }
  return ($statusObj | ConvertTo-Json)
}

function Move-FinishedTicket {
  param(
    [string]$Agent,
    [string]$Id,
    [string]$TicketPath,
    [string]$TicketName,
    [string]$WorkDir,
    [string]$StatusJson
  )
  $doneDir = Join-Path $relay "done\$Agent"
  New-Item -ItemType Directory -Force -Path $doneDir | Out-Null
  Move-Item -Force -LiteralPath $TicketPath -Destination (Join-Path $doneDir (Get-VisibleName $TicketName))
  $resultSrc = Join-Path $WorkDir 'result.md'
  $stem = Get-VisibleName $Id
  if (Test-Path -LiteralPath $resultSrc) {
    Copy-Item -Force -LiteralPath $resultSrc -Destination (Join-Path $doneDir "$stem-result.md")
  }
  Write-Utf8 (Join-Path $doneDir "$stem-status.json") $StatusJson
}

$claimed = @()

foreach ($agentProp in $routes.agents.PSObject.Properties) {
  $agent = $agentProp.Name
  $cfg = $agentProp.Value
  $inbox = Join-Path $relay "inbox\$agent"
  if (-not (Test-Path $inbox)) { continue }

  # -Force: on Linux and macOS, Get-ChildItem treats a name that starts with a dot as hidden.
  Get-ChildItem -Path $inbox -Filter '*.json' -File -Force | ForEach-Object {
    $ticketPath = $_.FullName
    $ticketName = $_.Name
    $ticket = $null
    try {
      $ticket = Read-TicketObject $ticketPath
    } catch {
      $rejectNote = $_.Exception.Message
      if ($rejectNote -notmatch '任务单不是') {
        $rejectNote = '任务单不是有效的 JSON，没有处理。/ Ticket is not valid JSON and was not processed. ' + $rejectNote
      }
      $claimed += Move-FailedTicket -Agent $agent -TicketPath $ticketPath -TicketName $ticketName -Id ([IO.Path]::GetFileNameWithoutExtension($ticketName)) -Note $rejectNote
      return
    }

    $id = [string]$ticket.id
    if (-not $id) { $id = [IO.Path]::GetFileNameWithoutExtension($ticketName) }
    if (-not (Test-SafeTicketId $id)) {
      $note = "任务单 id 不能当作一个文件夹名，没有处理，也没有在智能体目录之外写文件。/ Ticket id is not a single folder name, so it was not processed and nothing was written outside the agent folder. id=$id"
      $claimed += Move-FailedTicket -Agent $agent -TicketPath $ticketPath -TicketName $ticketName -Id $id -Note $note
      return
    }
    $to = [string]$ticket.to
    if ($to -and $to -ne $agent) {
      Write-Output "SKIP $id : ticket says to=$to but sits in inbox\$agent"
      return
    }

    $workdir = Resolve-TicketWorkDir (Join-Path $agentsRoot $agent) $id
    New-Item -ItemType Directory -Force -Path $workdir | Out-Null

    $taskText = [string]$ticket.task
    $taskFile = Join-Path $workdir 'task.md'
    Write-Utf8 $taskFile ("# 任务 $id`r`n`r`n派给：$agent`r`n`r`n$taskText`r`n")

    $runningDir = Join-Path $relay "running\$agent"
    New-Item -ItemType Directory -Force -Path $runningDir | Out-Null
    $runningPath = Join-Path $runningDir $ticketName
    Move-Item -Force -LiteralPath $ticketPath -Destination $runningPath

    $status = 'waiting-for-agent'
    $note = '任务已放进任务文件夹，这次没有拉起智能体。'

    if ($cfg.mode -eq 'cli' -and $Launch) {
      $launched = Invoke-TicketLaunch -Agent $agent -Cfg $cfg -TaskText $taskText -WorkDir $workdir
      $status = $launched.Status
      $note = $launched.Note
    } elseif ($cfg.mode -eq 'cli') {
      $status = 'ready-to-launch'
      $note = '有命令行，但这次没有加 -Launch，所以没有拉起智能体。'
    }

    $statusJson = Write-TicketStatus -Id $id -Agent $agent -Status $status -WorkDir $workdir -Note $note
    Write-Utf8 (Join-Path $workdir 'status.json') $statusJson

    if ($status -eq 'finished' -or $status -eq 'failed') {
      Move-FinishedTicket -Agent $agent -Id $id -TicketPath $runningPath -TicketName $ticketName -WorkDir $workdir -StatusJson $statusJson
    }

    $claimed += "$agent/$id => $status"
  }
}

if ($Resume) {
  foreach ($agentProp in $routes.agents.PSObject.Properties) {
    $agent = $agentProp.Name
    $cfg = $agentProp.Value
    $runningDir = Join-Path $relay "running\$agent"
    if (-not (Test-Path $runningDir)) { continue }

    foreach ($file in @(Get-ChildItem -Path $runningDir -Filter '*.json' -File -Force)) {
      $runningPath = $file.FullName
      $ticketName = $file.Name
      $ticket = $null
      try {
        $ticket = Read-TicketObject $runningPath
      } catch {
        $rejectNote = $_.Exception.Message
        if ($rejectNote -notmatch '任务单不是') {
          $rejectNote = '任务单不是有效的 JSON，没有处理。/ Ticket is not valid JSON and was not processed. ' + $rejectNote
        }
        $claimed += Move-FailedTicket -Agent $agent -TicketPath $runningPath -TicketName $ticketName -Id ([IO.Path]::GetFileNameWithoutExtension($ticketName)) -Note $rejectNote
        continue
      }

      $id = [string]$ticket.id
      if (-not $id) { $id = [IO.Path]::GetFileNameWithoutExtension($ticketName) }
      if (-not (Test-SafeTicketId $id)) {
        $note = "任务单 id 不能当作一个文件夹名，没有处理，也没有在智能体目录之外写文件。/ Ticket id is not a single folder name, so it was not processed and nothing was written outside the agent folder. id=$id"
        $claimed += Move-FailedTicket -Agent $agent -TicketPath $runningPath -TicketName $ticketName -Id $id -Note $note
        continue
      }

      $workdir = Resolve-TicketWorkDir (Join-Path $agentsRoot $agent) $id
      $statusPath = Join-Path $workdir 'status.json'
      $prev = $null
      if (Test-Path -LiteralPath $statusPath) {
        try { $prev = [string]((Get-Content -Raw -Encoding UTF8 -LiteralPath $statusPath | ConvertFrom-Json).status) } catch { $prev = $null }
      }
      if ($prev -ne 'ready-to-launch' -and $prev -ne 'waiting-for-agent') {
        $shown = 'unknown'
        if ($prev) { $shown = $prev }
        $claimed += "$agent/$id => skipped (status in running is $shown, not resumed)"
        continue
      }

      $to = [string]$ticket.to
      if ($to -and $to -ne $agent) {
        $claimed += "SKIP $id : ticket says to=$to but sits in running\$agent"
        continue
      }

      New-Item -ItemType Directory -Force -Path $workdir | Out-Null
      $taskText = [string]$ticket.task
      $taskFile = Join-Path $workdir 'task.md'
      if (-not (Test-Path -LiteralPath $taskFile)) {
        Write-Utf8 $taskFile ("# 任务 $id`r`n`r`n派给：$agent`r`n`r`n$taskText`r`n")
      }

      if ($cfg.mode -ne 'cli') {
        $claimed += "$agent/$id => $prev (slot is not cli mode, resume does not launch it)"
        continue
      }
      if (-not $Launch) {
        $claimed += "$agent/$id => $prev (resume also needs -Launch)"
        continue
      }

      $launched = Invoke-TicketLaunch -Agent $agent -Cfg $cfg -TaskText $taskText -WorkDir $workdir -Prefix '续跑：'
      $statusJson = Write-TicketStatus -Id $id -Agent $agent -Status $launched.Status -WorkDir $workdir -Note $launched.Note
      Write-Utf8 $statusPath $statusJson
      Move-FinishedTicket -Agent $agent -Id $id -TicketPath $runningPath -TicketName $ticketName -WorkDir $workdir -StatusJson $statusJson
      $claimed += "$agent/$id => $($launched.Status) (resumed)"
    }
  }
}

if ($claimed.Count -eq 0) {
  Write-Output '没有新的任务单。'
} else {
  $claimed | ForEach-Object { Write-Output $_ }
}
