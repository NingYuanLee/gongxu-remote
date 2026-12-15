param([string]$Path, [int]$YMin = 100, [int]$YMax = 300)
$j = Get-Content $Path -Raw | ConvertFrom-Json
function Walk($n) {
  $a = $n.attributes
  if ($null -eq $a) { return }
  $txt = $a.text
  $tp = $a.type
  $b = $a.bounds
  if ($b -match '\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]') {
    $x1 = [int]$matches[1]; $y1 = [int]$matches[2]; $x2 = [int]$matches[3]; $y2 = [int]$matches[4]
    $hasText = ($null -ne $txt -and $txt -ne '')
    if (($hasText -or $tp -eq 'Text') -and $y1 -ge $YMin -and $y1 -le $YMax) {
      Write-Output ("type={0} text='{1}' bounds={2} w={3} h={4}" -f $tp, $txt, $b, ($x2 - $x1), ($y2 - $y1))
    }
  }
  if ($n.children) { foreach ($c in $n.children) { Walk $c } }
}
Walk $j
