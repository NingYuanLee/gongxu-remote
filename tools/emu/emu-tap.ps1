# 按布局树文本定位控件并点击：dumpLayout → 按 text 精确/包含匹配 → 取 bounds 中心点注入点击。
# -List 列出当前界面所有带文本节点（文本 | bounds | clickable），用于核对界面状态而不必看截图。
param(
  [string]$Text = '',
  [int]$Index = 0,
  [switch]$Last,
  [switch]$Contains,
  [switch]$DumpOnly,
  [switch]$List
)
$ErrorActionPreference = 'Stop'
$hdc = 'D:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
$serial = '127.0.0.1:5555'
$tmp = Join-Path $env:TEMP 'lq-layout.json'
& $hdc -t $serial shell 'uitest dumpLayout -p /data/local/tmp/layout.json' | Out-Null
& $hdc -t $serial file recv /data/local/tmp/layout.json $tmp | Out-Null
$json = Get-Content -Raw -Path $tmp | ConvertFrom-Json
$found = New-Object System.Collections.ArrayList
function Walk($node) {
  if ($null -eq $node) { return }
  $a = $node.attributes
  if ($null -ne $a -and -not [string]::IsNullOrEmpty($a.text)) {
    $hit = if ($Contains) { $a.text -like "*$Text*" } else { $a.text -eq $Text }
    if ($hit) { [void]$found.Add($a) }
  }
  if ($null -ne $node.children) { foreach ($c in $node.children) { Walk $c } }
}
Walk $json
if ($List) { foreach ($n in $found) { "$($n.text) | $($n.bounds) | clickable=$($n.clickable)" }; exit 0 }
if ($found.Count -eq 0) { "not-found text=$Text"; exit 2 }
# Dialog buttons come after the page they cover in the layout tree; -Last picks the topmost.
if ($Last) { $Index = $found.Count - 1 }
if ($Index -ge $found.Count) { "index-out-of-range text=$Text count=$($found.Count)"; exit 3 }
$a = $found[$Index]
$m = [regex]::Match($a.bounds, '^\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]$')
if (-not $m.Success) { "bad-bounds $($a.bounds)"; exit 4 }
$x1 = [int]$m.Groups[1].Value; $y1 = [int]$m.Groups[2].Value
$x2 = [int]$m.Groups[3].Value; $y2 = [int]$m.Groups[4].Value
$cx = [int](($x1 + $x2) / 2); $cy = [int](($y1 + $y2) / 2)
if ($DumpOnly) { "text=$($a.text) bounds=$($a.bounds) center=$cx,$cy count=$($found.Count)"; exit 0 }
& $hdc -t $serial shell "uitest uiInput click $cx $cy" | Out-Null
"clicked text=$($a.text) center=$cx,$cy count=$($found.Count)"
