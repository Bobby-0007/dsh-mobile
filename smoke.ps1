param(
  [string]$Base = "http://172.26.41.74:8100",
  [string]$Mode = "script",
  [string]$Goal = "",
  [int]$Steps = 12,
  [string]$ModelBase = "",
  [string]$Model = "",
  [string]$ApiKey = "",
  [switch]$Poll,
  [string]$JobId = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Invoke-Dsh {
  param([string]$Method, [string]$Path, $Body)
  $uri = "$Base$Path"
  if ($null -ne $Body) {
    $json = $Body | ConvertTo-Json -Depth 8 -Compress
    return Invoke-RestMethod -Method $Method -Uri $uri -Body $json -ContentType "application/json" -TimeoutSec 60
  }
  return Invoke-RestMethod -Method $Method -Uri $uri -TimeoutSec 60
}

Write-Host "== ping =="
$ping = Invoke-Dsh -Method GET -Path "/dsh/ping"
$ping | ConvertTo-Json -Depth 4

if ($Mode -eq "status") {
  Write-Host "== jobs =="
  (Invoke-Dsh -Method GET -Path "/dsh/jobs") | ConvertTo-Json -Depth 4
  if ($JobId) {
    Write-Host "== job $JobId =="
    (Invoke-Dsh -Method GET -Path "/dsh/jobs/$JobId") | ConvertTo-Json -Depth 6
  }
  return
}

if ($Mode -eq "script") {
  $script = @(
    "launch:com.apple.mobilesafari",
    "wait:3",
    "source",
    "activeapp",
    "launch:com.apple.Preferences",
    "wait:2",
    "activeapp",
    "source",
    "returnself"
  )
  $payload = @{ goal = "script smoke test"; cfg = @{ script = $script } }
} else {
  if (-not $Goal) { throw "goal mode needs -Goal" }
  $cfg = @{ steps = $Steps }
  if ($ModelBase) { $cfg["modelBase"] = $ModelBase }
  if ($Model) { $cfg["model"] = $Model }
  if ($ApiKey) { $cfg["key"] = $ApiKey }
  $payload = @{ goal = $Goal; cfg = $cfg }
}

Write-Host "== submit =="
$created = Invoke-Dsh -Method POST -Path "/dsh/jobs" -Body $payload
$created | ConvertTo-Json -Depth 4
$id = $created.id

if (-not $Poll) {
  Write-Host "job id: $id"
  return
}

$deadline = (Get-Date).AddMinutes(10)
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Seconds 3
  $job = Invoke-Dsh -Method GET -Path "/dsh/jobs/$id"
  Write-Host ("[{0}] {1} steps={2}" -f (Get-Date -Format "HH:mm:ss"), $job.status, $job.steps.Count)
  if ($job.status -in @("succeeded", "failed", "stopped")) {
    Write-Host "== final =="
    $job | ConvertTo-Json -Depth 6
    break
  }
}
