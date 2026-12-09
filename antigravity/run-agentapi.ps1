param(
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$AgentArgs
)

$daemon = Join-Path $env:USERPROFILE '.gemini\antigravity\daemon'
$hub = Get-ChildItem $daemon -Filter 'hub_*.json' -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending |
  ForEach-Object {
    $j = Get-Content $_.FullName -Raw | ConvertFrom-Json
    if (Get-Process -Id $j.pid -ErrorAction SilentlyContinue) { $j }
  } |
  Select-Object -First 1

if (-not $hub) {
  Write-Error '没有正在运行的 Antigravity language server'
  exit 2
}

$env:ANTIGRAVITY_LS_ADDRESS = "127.0.0.1:$($hub.httpPort)"
$env:ANTIGRAVITY_CSRF_TOKEN = $hub.csrfToken
$env:ANTIGRAVITY_LS_VERSION = $hub.lsVersion

$agentapi = $env:ANTIGRAVITY_AGENTAPI
if (-not $agentapi) {
  $agentapi = Join-Path $env:USERPROFILE '.gemini\antigravity\bin\agentapi.bat'
}
if (-not (Test-Path $agentapi)) {
  Write-Error "找不到反重力命令行：$agentapi。可用环境变量 ANTIGRAVITY_AGENTAPI 指定。"
  exit 2
}

& $agentapi @AgentArgs
exit $LASTEXITCODE
