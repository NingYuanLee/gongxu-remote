# 模拟器场景驱动：清空 ID 输入框 → 输入目标 → 点连接 → 等待 → 截图 + 导出布局树文本。
# 目标 ID 首位数字选择替身内核场景（1 成功 / 2 密码 / 3 首错 / 4 两步验证 / 5 被拒 /
# 6 连上 5s 断开 / 7 永不响应 / 8 事件通道中断 / 9 sessionStart 失败 / 0 收回键盘权限）。
# 依赖：模拟器在线（hdc list targets 有 127.0.0.1:5555）、应用已装且已配好服务器参数。
param(
  [Parameter(Mandatory=$true)][string]$Target,
  [int]$WaitSec = 6,
  [string]$Shot = 'scenario.jpeg',
  [int]$ClearCount = 24,
  [switch]$NoConnect
)
$ErrorActionPreference = 'Stop'
$hdc = 'D:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
$serial = '127.0.0.1:5555'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = Join-Path $root 'tests\out\emu'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
function D([string]$what) { & $hdc -t $serial shell $what | Out-Null }
D 'uitest uiInput click 640 633'
Start-Sleep -Milliseconds 350
D ((@('uitest uiInput keyEvent 2055') * $ClearCount) -join '; ')
Start-Sleep -Milliseconds 250
D "uitest uiInput inputText 640 633 $Target"
Start-Sleep -Milliseconds 350
if (-not $NoConnect) { D 'uitest uiInput click 640 829' }
Start-Sleep -Seconds $WaitSec
D 'snapshot_display -f /data/local/tmp/shot.jpeg'
& $hdc -t $serial file recv /data/local/tmp/shot.jpeg (Join-Path $dir $Shot) | Out-Null
D 'uitest dumpLayout -p /data/local/tmp/layout.json'
$tmp = Join-Path $env:TEMP 'lq-layout-scn.json'
& $hdc -t $serial file recv /data/local/tmp/layout.json $tmp | Out-Null
$json = Get-Content -Raw -Path $tmp | ConvertFrom-Json
$lines = New-Object System.Collections.ArrayList
function Walk($node) {
  if ($null -eq $node) { return }
  $a = $node.attributes
  if ($null -ne $a -and -not [string]::IsNullOrEmpty($a.text)) { [void]$lines.Add("$($a.text) | $($a.bounds) | clickable=$($a.clickable)") }
  if ($null -ne $node.children) { foreach ($c in $node.children) { Walk $c } }
}
Walk $json
$txt = Join-Path $dir (($Shot -replace '\.jpe?g$', '') + '.txt')
$lines | Set-Content -Path $txt -Encoding UTF8
"target=$Target shot=$Shot texts=$($lines.Count)"
