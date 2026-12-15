# 模拟器场景矩阵：依次跑替身内核场景 0–9，每个场景先回到连接页，再截图 + 导出布局树文本，
# 最后按预期文本判定通过/失败。任一场景失败仍会继续跑完，但脚本以非零码退出。
# 依赖：模拟器在线（hdc list targets 有 127.0.0.1:5555）、应用已装且已配好服务器参数。
param(
  [string[]]$Scenarios = @('0', '1', '2', '3', '4', '5', '6', '7', '8', '9'),
  [string]$Serial = '127.0.0.1:5555',
  [string]$Bundle = 'com.lingqi.lingqiremote'
)
$ErrorActionPreference = 'Stop'
$hdc = 'D:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
$here = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $here)
$dir = Join-Path $root 'tests\out\emu'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$scenarioScript = Join-Path $here 'emu-scenario.ps1'
$tapScript = Join-Path $here 'emu-tap.ps1'

$expect = @{
  '0' = '只读'
  '1' = '隐藏侧键'
  '2' = '需要密码'
  '3' = '密码不正确'
  '4' = '两步验证'
  '5' = '被控端拒绝'
  '6' = '远端连接已结束'
  '7' = '连接超时'
  '8' = '连接通道已断开'
  '9' = '无法启动会话'
}

function Get-Texts {
  $lines = & powershell -NoProfile -ExecutionPolicy Bypass -File $tapScript -List -Contains -Text ''
  if ($null -eq $lines) { return @() }
  return @($lines | Where-Object { $_ -notmatch '^not-found' })
}

function Tap([string]$text, [switch]$Last) {
  $extra = @()
  if ($Last) { $extra += '-Last' }
  & powershell -NoProfile -ExecutionPolicy Bypass -File $tapScript -Text $text @extra | Out-Null
  Start-Sleep -Milliseconds 500
}

function Start-App {
  & $hdc -t $Serial shell "aa start -b $Bundle -a EntryAbility" | Out-Null
  Start-Sleep -Seconds 2
}

# Return to the connect page from any state left by the previous scenario.
function Reset-ToConnectPage {
  for ($attempt = 0; $attempt -lt 10; $attempt++) {
    $joined = (Get-Texts) -join "`n"
    # The exit dialog is on top of the bar; its '断开' is the last node with that text.
    if ($joined -match '继续控制') { Tap '断开' -Last; continue }
    if ($joined -match '以后再说') { Tap '以后再说'; continue }
    if ($joined -match '需要密码') { Tap '稍后'; continue }
    if ($joined -match '两步验证') { Tap '取消'; continue }
    if ($joined -match '服务器已变更') { Tap '取消'; continue }
    if ($joined -match '连接已断开') { Tap '返回'; continue }
    if ($joined -match '收起' -or $joined -match '工具') { Tap '断开'; continue }
    if ($joined -match '灵栖远控') { return }
    if ($attempt -eq 0) { Start-App; continue }
    throw "无法识别当前界面，前 6 行：`n$((Get-Texts | Select-Object -First 6) -join "`n")"
  }
  throw '十步内没有回到连接页'
}

$targets = & $hdc list targets
if (-not ($targets -match [regex]::Escape($Serial))) {
  Write-Error "模拟器不在线：hdc list targets 里没有 $Serial"
  exit 1
}

$results = New-Object System.Collections.ArrayList
foreach ($scenario in $Scenarios) {
  if (-not $expect.ContainsKey($scenario)) { throw "未知场景：$scenario" }
  Reset-ToConnectPage
  $target = $scenario + '00000'
  $shot = "s$scenario-matrix.jpeg"
  $wait = 7
  if ($scenario -eq '7') { $wait = 50 }
  if ($scenario -eq '0' -or $scenario -eq '6' -or $scenario -eq '8') { $wait = 9 }
  & powershell -NoProfile -ExecutionPolicy Bypass -File $scenarioScript -Target $target -WaitSec $wait -Shot $shot |
    ForEach-Object { Write-Output $_ }
  $txt = Join-Path $dir (($shot -replace '\.jpe?g$', '') + '.txt')
  $texts = @()
  if (Test-Path -LiteralPath $txt) { $texts = Get-Content -LiteralPath $txt }
  $joined = $texts -join "`n"
  $ok = $joined.Contains($expect[$scenario])
  $reason = if ($ok) { 'ok' } else { "缺少预期文本「$($expect[$scenario])」" }
  [void]$results.Add("scenario=$scenario target=$target shot=$shot result=$reason")
  Write-Output "scenario=$scenario result=$reason"
}

$summary = Join-Path $dir 'matrix-summary.txt'
$results | Set-Content -LiteralPath $summary -Encoding UTF8
$failed = @($results | Where-Object { $_ -notmatch 'result=ok$' })
Write-Output "summary=$summary passed=$($results.Count - $failed.Count)/$($results.Count)"
if ($failed.Count -gt 0) { exit 1 }
