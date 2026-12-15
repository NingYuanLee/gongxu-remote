<#
.SYNOPSIS
    签名就绪后的一键流程：构建 → 验签 → 装机 → 启动 → 抓日志 → 截图。

.DESCRIPTION
    依赖 tools\build_hap.ps1（构建与验签）。证据写入 tests\out\device\，
    该目录已被 .gitignore 忽略。控制台输出会掩码设备序列号、UDID 等长十六进制串。

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -DryRun
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -SkipBuild
#>
[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$DryRun,
    [int]$LogSeconds = 20,
    [string]$Serial = '',
    [string]$HapPath = '',
    [switch]$SkipVerify,
    [string]$EvidenceDir = ''
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$ide = 'D:\Program Files\Huawei\DevEco Studio'
$hdc = Join-Path $ide 'sdk\default\openharmony\toolchains\hdc.exe'
$java = Join-Path $ide 'jbr\bin\java.exe'
$signTool = Join-Path $ide 'sdk\default\openharmony\toolchains\lib\hap-sign-tool.jar'
$outDir = Join-Path $root 'entry\build\default\outputs\default'
$evidence = if ($EvidenceDir -ne '') { $EvidenceDir } else { Join-Path $root 'tests\out\device' }
$bundle = 'com.lingqi.lingqiremote'
$ability = 'EntryAbility'

function Write-Step([string]$text) { Write-Host ('== ' + $text) }

function Mask-Text([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return '' }
    return [regex]::Replace($text, '\b[0-9A-Fa-f]{8,}\b', '[设备号]')
}

function Invoke-Hdc {
    param([string[]]$Arguments, [switch]$AllowFail)
    $all = @()
    if ($Serial -ne '') { $all += @('-t', $Serial) }
    $all += $Arguments
    $out = & $hdc @all 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String)
    if ((-not $AllowFail) -and ($code -ne 0)) {
        throw ('hdc 失败（退出码 ' + $code + '）：' + (Mask-Text $text))
    }
    return [pscustomobject]@{ Code = $code; Text = $text }
}

function Select-Hap {
    if ($HapPath -ne '') {
        if (-not (Test-Path -LiteralPath $HapPath)) { throw ('指定的包不存在：' + $HapPath) }
        return (Get-Item -LiteralPath $HapPath)
    }
    $signed = @(Get-ChildItem -LiteralPath $outDir -Filter '*.hap' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch 'unsigned' } |
        Sort-Object LastWriteTime -Descending)
    if ($signed.Count -gt 0) { return $signed[0] }
    return $null
}

$required = @($hdc)
if (-not $SkipVerify) { $required += @($java, $signTool) }
foreach ($tool in $required) {
    if (-not (Test-Path -LiteralPath $tool)) { throw ('缺少工具：' + $tool) }
}

$hap = Select-Hap

if ($DryRun) {
    Write-Step 'DryRun：只检查环境与选包，不接触设备'
    Write-Host ('工具：hdc / java / hap-sign-tool 均存在')
    Write-Host ('选中的包：' + $(if ($hap) { $hap.Name + '（' + $hap.Length + ' 字节）' } else { '无（只有未签名包，需要先完成签名）' }))
    Write-Host '计划步骤：'
    if ($HapPath -ne '') {
        Write-Host '  1. 构建：跳过（使用 -HapPath 指定的包）'
    } else {
        Write-Host '  1. 构建：tools\build_hap.ps1（-SkipBuild 可跳过）'
    }
    if ($SkipVerify) {
        Write-Host '  2. 验签：跳过（-SkipVerify，用于未签名的模拟器替身包）'
    } else {
        Write-Host '  2. 验签：hap-sign-tool verify-app'
    }
    Write-Host '  3. 装机：hdc install -r <hap>'
    Write-Host ('  4. 启动：hdc shell aa start -a ' + $ability + ' -b ' + $bundle)
    Write-Host ('  5. 日志：hdc shell hilog 抓 ' + $LogSeconds + ' 秒 → ' + (Join-Path $evidence 'hilog-all.txt') + ' 与 hilog-app.txt')
    Write-Host ('  6. 截图：hdc shell snapshot_display（失败时改用 screenshot）→ ' + (Join-Path $evidence 'screen.jpeg'))
    exit 0
}

Write-Step '检查设备'
$rawTargets = & $hdc list targets 2>$null
$targets = @($rawTargets | Where-Object { $_ -and ($_.Trim() -ne '') -and ($_ -notmatch 'Empty') })
if ($targets.Count -eq 0) {
    Write-Host '未检测到设备：请先用数据线连接，或在手机开启无线调试后执行 hdc tconn <ip>:<port>。'
    exit 2
}
if (($targets.Count -gt 1) -and ($Serial -eq '')) {
    Write-Host ('检测到 ' + $targets.Count + ' 台设备：请用 -Serial 指定其中一台（不要把序列号贴到对话里）。')
    exit 2
}
Write-Host ('已连接设备数：' + $targets.Count)

New-Item -ItemType Directory -Force -Path $evidence | Out-Null
$summary = New-Object System.Collections.Generic.List[string]
$summary.Add('时间：' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))

if (($HapPath -eq '') -and (-not $SkipBuild)) {
    Write-Step '构建（tools\build_hap.ps1）'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\build_hap.ps1')
    if ($LASTEXITCODE -ne 0) { throw '构建失败' }
    $hap = Select-Hap
}

if (-not $hap) {
    Write-Host '只有未签名包：先在 DevEco Studio 完成签名，再重新运行。'
    exit 3
}
Write-Host ('使用包：' + $hap.Name + '（' + $hap.Length + ' 字节）')
$summary.Add('包：' + $hap.Name + ' ' + $hap.Length + ' 字节')

if ($SkipVerify) {
    Write-Step '验签：已按 -SkipVerify 跳过（未签名包，例如模拟器替身包）'
    $summary.Add('验签：跳过')
} else {
Write-Step '验签'
$tmp = Join-Path $env:TEMP 'lingqiRemote-verify'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
# hap-sign-tool writes informational lines to stderr; merge them as data, not as a terminating error.
$verifyPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$verifyOut = & $java -jar $signTool verify-app -inFile $hap.FullName -outCertChain (Join-Path $tmp 'certChain.cer') -outProfile (Join-Path $tmp 'profile.p7b') 2>&1
$verifyCode = $LASTEXITCODE
$ErrorActionPreference = $verifyPreference
$verifyText = ($verifyOut | Out-String)
Set-Content -LiteralPath (Join-Path $evidence 'verify.txt') -Value $verifyText -Encoding UTF8
if ($verifyCode -ne 0) {
    Write-Host ('验签失败：' + (Mask-Text $verifyText))
    exit 4
}
Write-Host '验签通过（证书链与 Profile 已写入临时目录，未打印内容）'
$summary.Add('验签：通过')
}

Write-Step '装机'
$install = Invoke-Hdc -Arguments @('install', '-r', $hap.FullName) -AllowFail
Set-Content -LiteralPath (Join-Path $evidence 'install.txt') -Value $install.Text -Encoding UTF8
$installOk = ($install.Code -eq 0) -and ($install.Text -match 'successfully')
Write-Host ('装机：' + $(if ($installOk) { '成功' } else { '失败 —— ' + (Mask-Text $install.Text) }))
$summary.Add('装机：' + $(if ($installOk) { '成功' } else { '失败' }))
if (-not $installOk) {
    Set-Content -LiteralPath (Join-Path $evidence 'summary.txt') -Value $summary -Encoding UTF8
    exit 5
}

Write-Step '启动'
$start = Invoke-Hdc -Arguments @('shell', 'aa', 'start', '-a', $ability, '-b', $bundle) -AllowFail
Set-Content -LiteralPath (Join-Path $evidence 'start.txt') -Value $start.Text -Encoding UTF8
$startOk = ($start.Text -match 'successfully')
Write-Host ('启动：' + $(if ($startOk) { '成功' } else { '失败 —— ' + (Mask-Text $start.Text) }))
$summary.Add('启动：' + $(if ($startOk) { '成功' } else { '失败' }))

Write-Step '抓日志'
$pidResult = Invoke-Hdc -Arguments @('shell', 'pidof', $bundle) -AllowFail
$appPid = (($pidResult.Text -split '\s+') | Where-Object { $_ -match '^\d+$' } | Select-Object -First 1)
if (-not $appPid) {
    $psResult = Invoke-Hdc -Arguments @('shell', 'ps', '-ef') -AllowFail
    $psLine = @($psResult.Text -split "`r?`n" | Where-Object { $_ -match [regex]::Escape($bundle) } | Select-Object -First 1)
    if ($psLine.Count -gt 0) {
        $fields = @($psLine[0] -split '\s+' | Where-Object { $_.Length -gt 0 })
        if ($fields.Count -ge 2 -and $fields[1] -match '^\d+$') { $appPid = $fields[1] }
    }
}
if ($appPid) { Write-Host '应用进程存在' } else { Write-Host '未取到应用进程号：日志将只按关键字过滤' }
$logAll = Join-Path $evidence 'hilog-all.txt'
$logErr = Join-Path $evidence 'hilog-stderr.txt'
$hdcArgs = @()
if ($Serial -ne '') { $hdcArgs += @('-t', $Serial) }
$hdcArgs += @('shell', 'hilog')
$proc = Start-Process -FilePath $hdc -ArgumentList $hdcArgs -RedirectStandardOutput $logAll -RedirectStandardError $logErr -PassThru -NoNewWindow
Start-Sleep -Seconds $LogSeconds
if (-not $proc.HasExited) { $proc.Kill() }
$lines = @(Get-Content -LiteralPath $logAll -ErrorAction SilentlyContinue)
$filtered = @($lines | Where-Object {
        ($appPid -and ($_ -match ('\b' + $appPid + '\b'))) -or
        ($_ -match 'lingqi') -or ($_ -match 'rustdesk')
    })
Set-Content -LiteralPath (Join-Path $evidence 'hilog-app.txt') -Value $filtered -Encoding UTF8
Write-Host ('日志：全部 ' + $lines.Count + ' 行，应用相关 ' + $filtered.Count + ' 行')
$summary.Add('日志：全部 ' + $lines.Count + ' 行，应用相关 ' + $filtered.Count + ' 行')

Write-Step '截图'
$remoteShot = '/data/local/tmp/lingqi_shot.jpeg'
$localShot = Join-Path $evidence 'screen.jpeg'
if (Test-Path -LiteralPath $localShot) { Remove-Item -LiteralPath $localShot -Force }
Invoke-Hdc -Arguments @('shell', 'snapshot_display', '-f', $remoteShot) -AllowFail | Out-Null
Invoke-Hdc -Arguments @('file', 'recv', $remoteShot, $localShot) -AllowFail | Out-Null
if (-not (Test-Path -LiteralPath $localShot)) {
    Invoke-Hdc -Arguments @('shell', 'screenshot', $remoteShot) -AllowFail | Out-Null
    Invoke-Hdc -Arguments @('file', 'recv', $remoteShot, $localShot) -AllowFail | Out-Null
}
Invoke-Hdc -Arguments @('shell', 'rm', $remoteShot) -AllowFail | Out-Null
if (Test-Path -LiteralPath $localShot) {
    Write-Host '截图：已保存'
    $summary.Add('截图：已保存')
} else {
    Write-Host '截图：未取到（不影响其他步骤）'
    $summary.Add('截图：未取到')
}

Set-Content -LiteralPath (Join-Path $evidence 'summary.txt') -Value $summary -Encoding UTF8
Write-Host ''
Write-Step '完成'
Write-Host ('证据目录：' + $evidence + '（已被 .gitignore 忽略，不进 Git）')
exit 0
