param(
  [switch]$Launch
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
  $scripts = Join-Path $env:APPDATA 'Python'
  if (Test-Path $scripts) {
    $found = Get-ChildItem $scripts -Recurse -Filter 'muse-cli.exe' -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending |
      Select-Object -First 1
    if ($found) { return $found.FullName }
  }
  throw '找不到 muse-cli。请设置环境变量 MUSE_CLI。'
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
  $npm = Join-Path $env:APPDATA 'npm'

  switch ($Agent) {
    'codex' {
      $r = Invoke-Captured -FilePath (Join-Path $npm 'codex.cmd') -ArgumentList @(
        'exec', '--skip-git-repo-check', '-m', 'gpt-6-astra', '-C', $WorkDir, '-o', $ResultFile, $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if (-not (Test-Path $ResultFile) -and $r.Stdout.Trim()) {
        Write-Utf8 $ResultFile $r.Stdout.Trim()
      }
      return $r
    }
    'opencode' {
      $r = Invoke-Captured -FilePath (Join-Path $npm 'opencode.cmd') -ArgumentList @(
        'run', $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'deepseek-harness' {
      $dsh = Find-Dsh
      $patch = Join-Path $agentsRoot 'deepseek-harness\enable-credentials.patch.yml'
      $args = @('--profile', 'headless')
      if (Test-Path -LiteralPath $patch) { $args += @('--patch', $patch) }
      $args += $TaskText
      $r = Invoke-Captured -FilePath $dsh -ArgumentList $args -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'workbuddy' {
      $r = Invoke-Captured -FilePath (Join-Path $npm 'codebuddy.cmd') -ArgumentList @(
        '-p', $TaskText
      ) -WorkDir $WorkDir -StdoutPath $stdoutPath -StderrPath $stderrPath -TimeoutSec 240
      if ($r.Stdout.Trim()) { Write-Utf8 $ResultFile $r.Stdout.Trim() }
      return $r
    }
    'hermes' {
      $hermes = Find-Hermes
      $hermesHome = $env:HERMES_HOME
      if (-not $hermesHome) {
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

$claimed = @()

foreach ($agentProp in $routes.agents.PSObject.Properties) {
  $agent = $agentProp.Name
  $cfg = $agentProp.Value
  $inbox = Join-Path $relay "inbox\$agent"
  if (-not (Test-Path $inbox)) { continue }

  Get-ChildItem -Path $inbox -Filter '*.json' -File | ForEach-Object {
    $ticketPath = $_.FullName
    $ticketName = $_.Name
    $ticket = Get-Content -Raw -Encoding UTF8 $ticketPath | ConvertFrom-Json
    $id = [string]$ticket.id
    if (-not $id) { $id = [IO.Path]::GetFileNameWithoutExtension($ticketName) }
    $to = [string]$ticket.to
    if ($to -and $to -ne $agent) {
      Write-Output "SKIP $id : ticket says to=$to but sits in inbox\$agent"
      return
    }

    $workdir = Join-Path $agentsRoot "$agent\$id"
    New-Item -ItemType Directory -Force -Path $workdir | Out-Null

    $taskText = [string]$ticket.task
    $taskFile = Join-Path $workdir 'task.md'
    Write-Utf8 $taskFile ("# 任务 $id`r`n`r`n派给：$agent`r`n`r`n$taskText`r`n")

    $runningDir = Join-Path $relay "running\$agent"
    New-Item -ItemType Directory -Force -Path $runningDir | Out-Null
    $runningPath = Join-Path $runningDir $ticketName
    Move-Item -Force $ticketPath $runningPath

    $status = 'waiting-for-agent'
    $note = '任务已放进任务文件夹，这次没有拉起智能体。'

    if ($cfg.mode -eq 'cli' -and $Launch) {
      $resultFile = Join-Path $workdir 'result.md'
      try {
        $run = Invoke-Agent -Agent $agent -TaskText $taskText -WorkDir $workdir -ResultFile $resultFile
        if ((Test-Path $resultFile) -and ((Get-Item $resultFile).Length -gt 0)) {
          $status = 'finished'
          $note = '本机智能体已回复，结果在任务文件夹的 result.md。'
        } elseif ($run -and $run.ExitCode -ne 0) {
          $status = 'failed'
          $note = "命令行退出码 $($run.ExitCode)，没有写出结果。"
        } else {
          $status = 'failed'
          $note = '命令行结束了，但没有拿到回复。'
        }
      } catch {
        $status = 'failed'
        $note = $_.Exception.Message
      }
    } elseif ($cfg.mode -eq 'cli') {
      $status = 'ready-to-launch'
      $note = '有命令行，但这次没有加 -Launch，所以没有拉起智能体。'
    }

    $statusObj = [ordered]@{
      id = $id
      to = $agent
      status = $status
      workdir = $workdir
      note = $note
      updated = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    }
    $statusJson = $statusObj | ConvertTo-Json
    Write-Utf8 (Join-Path $workdir 'status.json') $statusJson

    if ($status -eq 'finished' -or $status -eq 'failed') {
      $doneDir = Join-Path $relay "done\$agent"
      New-Item -ItemType Directory -Force -Path $doneDir | Out-Null
      Move-Item -Force $runningPath (Join-Path $doneDir $ticketName)
      $resultSrc = Join-Path $workdir 'result.md'
      if (Test-Path $resultSrc) {
        Copy-Item -Force $resultSrc (Join-Path $doneDir "$id-result.md")
      }
      Write-Utf8 (Join-Path $doneDir "$id-status.json") $statusJson
    }

    $claimed += "$agent/$id => $status"
  }
}

if ($claimed.Count -eq 0) {
  Write-Output '没有新的任务单。'
} else {
  $claimed | ForEach-Object { Write-Output $_ }
}
