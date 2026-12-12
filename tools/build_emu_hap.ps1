<#
.SYNOPSIS
    替身构建：产出一个不链接远控内核、可装到 x86_64 本地模拟器的未签名 HAP。

.DESCRIPTION
    不改动产品工程。按白名单把工程复制到暂存目录，在副本里：
      * 把适配层的内核导入换成 tools\emu\EmuKernel.ets（纯 ArkTS 假内核，同名同 JSON 契约）；
      * 用不含内核依赖、不含签名配置的最小配置替换根 oh-package.json5、
        build-profile.json5 与 entry\build-profile.json5；
      * 不复制 libs\、oh_modules\、.sign\、tests\、tools\ 与任何文档。
    产物只用于在模拟器上验证界面、状态机与触控引擎：不连接任何服务器，不渲染画面，
    也不解决真机签名。

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_emu_hap.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_emu_hap.ps1 -StageRoot D:\tmp\emu
#>
[CmdletBinding()]
param(
  [string]$DevEcoHome = $env:DEVECO_STUDIO_HOME,
  [string]$StageRoot = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($DevEcoHome)) {
  $DevEcoHome = 'D:\Program Files\Huawei\DevEco Studio'
}

$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$marker = '.lingqi-emu-stage'

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
  $StageRoot = Join-Path (Split-Path -Parent $projectRoot) 'work\emu-build'
}
$stageRootFull = [System.IO.Path]::GetFullPath($StageRoot)
$stageProject = Join-Path $stageRootFull 'lingqiRemote'
$outDir = Join-Path $stageRootFull 'out'

# The stand-in must never write inside the product project.
if ($stageRootFull.StartsWith($projectRoot + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
  throw ('暂存目录不能位于产品工程内：' + $stageRootFull)
}
if ($stageProject.TrimEnd('\') -eq $projectRoot.TrimEnd('\')) {
  throw '暂存目录不能就是产品工程本身'
}

$hvigorw = Join-Path $DevEcoHome 'tools\hvigor\bin\hvigorw.bat'
$ohpm = Join-Path $DevEcoHome 'tools\ohpm\bin\ohpm.bat'
foreach ($tool in @($hvigorw, $ohpm)) {
  if (-not (Test-Path -LiteralPath $tool)) {
    throw ('未找到 DevEco Studio 工具：' + $tool + '（用 -DevEcoHome 指定安装目录）')
  }
}

$adapterSource = Join-Path $projectRoot 'entry\src\main\ets\adapter\RustDeskAdapter.ets'
$emuSource = Join-Path $PSScriptRoot 'emu\EmuKernel.ets'
foreach ($file in @($adapterSource, $emuSource)) {
  if (-not (Test-Path -LiteralPath $file)) {
    throw ('缺少文件：' + $file)
  }
}

function Write-TextFile([string]$path, [string]$text) {
  $encoding = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($path, $text, $encoding)
}

function Get-ConfigString([string]$text, [string]$name, [string]$fallback) {
  $pattern = '"' + [regex]::Escape($name) + '"\s*:\s*"([^"]*)"'
  $found = [regex]::Match($text, $pattern)
  if ($found.Success) {
    return $found.Groups[1].Value
  }
  return $fallback
}

# ---- staging ---------------------------------------------------------------------------

if (Test-Path -LiteralPath $stageProject) {
  if (-not (Test-Path -LiteralPath (Join-Path $stageProject $marker))) {
    throw ('暂存目录已存在但不是本脚本创建的，拒绝删除：' + $stageProject)
  }
  Remove-Item -LiteralPath $stageProject -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stageProject | Out-Null

$copies = @(
  @('AppScope', 'AppScope'),
  @('entry\src', 'entry\src'),
  @('entry\hvigorfile.ts', 'entry\hvigorfile.ts'),
  @('entry\oh-package.json5', 'entry\oh-package.json5'),
  @('hvigor\hvigor-config.json5', 'hvigor\hvigor-config.json5'),
  @('hvigorfile.ts', 'hvigorfile.ts')
)
foreach ($pair in $copies) {
  $from = Join-Path $projectRoot $pair[0]
  $to = Join-Path $stageProject $pair[1]
  if (-not (Test-Path -LiteralPath $from)) {
    throw ('产品工程缺少：' + $from)
  }
  $parent = Split-Path -Parent $to
  if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
  }
  Copy-Item -LiteralPath $from -Destination $to -Recurse -Force
}
# Only an SDK path; it carries no signing material.
$localProperties = Join-Path $projectRoot 'local.properties'
if (Test-Path -LiteralPath $localProperties) {
  Copy-Item -LiteralPath $localProperties -Destination (Join-Path $stageProject 'local.properties') -Force
}

# Fresh configuration: no kernel dependency, no signing config, nothing copied from .sign.
$rootProfile = [System.IO.File]::ReadAllText((Join-Path $projectRoot 'build-profile.json5'))
$rootPackage = [System.IO.File]::ReadAllText((Join-Path $projectRoot 'oh-package.json5'))
$compatible = Get-ConfigString $rootProfile 'compatibleSdkVersion' '26.0.0'
$target = Get-ConfigString $rootProfile 'targetSdkVersion' '26.0.0'
$compile = Get-ConfigString $rootProfile 'compileSdkVersion' '26.0.1'
$runtimeOs = Get-ConfigString $rootProfile 'runtimeOS' 'HarmonyOS'
$modelVersion = Get-ConfigString $rootPackage 'modelVersion' '26.0.1'
foreach ($value in @($compatible, $target, $compile, $modelVersion)) {
  if ($value -notmatch '^[0-9]+(\.[0-9]+)*$') {
    throw ('版本号取值异常，已中止：' + $value)
  }
}
if ($runtimeOs -notmatch '^[A-Za-z]+$') {
  throw 'runtimeOS 取值异常，已中止'
}

$rootProfileText = @"
{
  "app": {
    "products": [
      {
        "name": "default",
        "compatibleSdkVersion": "$compatible",
        "targetSdkVersion": "$target",
        "compileSdkVersion": "$compile",
        "runtimeOS": "$runtimeOs",
        "buildOption": {
          "strictMode": {
            "caseSensitiveCheck": true,
            "useNormalizedOHMUrl": true
          }
        }
      }
    ],
    "buildModeSet": [
      {
        "name": "debug"
      },
      {
        "name": "release"
      }
    ]
  },
  "modules": [
    {
      "name": "entry",
      "srcPath": "./entry",
      "targets": [
        {
          "name": "default",
          "applyToProducts": [
            "default"
          ]
        }
      ]
    }
  ]
}
"@
Write-TextFile (Join-Path $stageProject 'build-profile.json5') $rootProfileText

$entryProfileText = @"
{
  "apiType": "stageMode",
  "buildOption": {
  },
  "targets": [
    {
      "name": "default"
    }
  ]
}
"@
Write-TextFile (Join-Path $stageProject 'entry\build-profile.json5') $entryProfileText

$rootPackageText = @"
{
  "modelVersion": "$modelVersion",
  "description": "灵栖远控 lingqiRemote 替身构建：不链接远控内核，仅用于本地模拟器。",
  "author": "lingqi",
  "license": "AGPL-3.0",
  "dependencies": {
  },
  "devDependencies": {
  },
  "dynamicDependencies": {
  }
}
"@
Write-TextFile (Join-Path $stageProject 'oh-package.json5') $rootPackageText

# ---- swap the kernel -------------------------------------------------------------------

$adapterPath = Join-Path $stageProject 'entry\src\main\ets\adapter\RustDeskAdapter.ets'
$adapterText = [System.IO.File]::ReadAllText($adapterPath)
$importLine = "from 'rustdesk-ohrs'"
$imports = ([regex]::Matches($adapterText, [regex]::Escape($importLine))).Count
if ($imports -ne 1) {
  throw ('适配层里的内核导入应恰好出现一次，实际 ' + $imports + ' 次')
}
Write-TextFile $adapterPath $adapterText.Replace($importLine, "from './EmuKernel'")

$emuPath = Join-Path $stageProject 'entry\src\main\ets\adapter\EmuKernel.ets'
Copy-Item -LiteralPath $emuSource -Destination $emuPath -Force

Write-TextFile (Join-Path $stageProject $marker) 'lingqiRemote stand-in stage; safe to delete.'

$scan = @(Get-ChildItem -LiteralPath (Join-Path $stageProject 'entry\src') -Recurse -File)
$scan += @(Get-Item -LiteralPath (Join-Path $stageProject 'oh-package.json5'))
$scan += @(Get-Item -LiteralPath (Join-Path $stageProject 'build-profile.json5'))
$scan += @(Get-Item -LiteralPath (Join-Path $stageProject 'entry\build-profile.json5'))
foreach ($file in $scan) {
  $text = [System.IO.File]::ReadAllText($file.FullName)
  if (($file.FullName -ne $emuPath) -and ($text -match 'rustdesk-ohrs')) {
    throw ('暂存工程里仍引用内核包：' + $file.FullName)
  }
  if ($text -match 'signingConfig|storePassword|keyPassword') {
    throw ('暂存工程里出现了签名配置：' + $file.FullName)
  }
}

# ---- build -----------------------------------------------------------------------------

$env:DEVECO_SDK_HOME = Join-Path $DevEcoHome 'sdk'
$env:JAVA_HOME = Join-Path $DevEcoHome 'jbr'
$env:NODE_HOME = Join-Path $DevEcoHome 'tools\node'
$env:PATH = "$env:NODE_HOME;$env:JAVA_HOME\bin;$env:PATH"

Push-Location $stageProject
try {
  & $ohpm install
  if ($LASTEXITCODE -ne 0) {
    throw ('ohpm install 失败，退出码 ' + $LASTEXITCODE)
  }
  & $hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug
  if ($LASTEXITCODE -ne 0) {
    throw ('hvigor 构建失败，退出码 ' + $LASTEXITCODE)
  }
}
finally {
  Pop-Location
}

# ---- check the result ------------------------------------------------------------------

$haps = @(Get-ChildItem -Path (Join-Path $stageProject 'entry\build\default\outputs') -Filter '*.hap' -Recurse -File |
  Sort-Object LastWriteTime -Descending)
if ($haps.Count -eq 0) {
  throw '没有产出 HAP'
}
$hap = $haps[0]
if ($hap.Name -notmatch 'unsigned') {
  throw ('产物不是未签名包，已中止：' + $hap.Name)
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($hap.FullName)
try {
  $entries = @($zip.Entries | ForEach-Object { [pscustomobject]@{ Name = $_.FullName; Length = $_.Length } })
}
finally {
  $zip.Dispose()
}

$native = @($entries | Where-Object { $_.Name -like 'libs/*' })
if ($native.Count -gt 0) {
  throw ('产物里出现了原生库，替身构建不应链接内核：' + (($native | ForEach-Object { $_.Name }) -join ', '))
}
if (-not ($entries | Where-Object { $_.Name -eq 'ets/modules.abc' })) {
  throw '产物里没有 ets/modules.abc'
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$target = Join-Path $outDir 'lingqiRemote-emu-unsigned.hap'
Copy-Item -LiteralPath $hap.FullName -Destination $target -Force

Write-Host '== 替身构建完成'
Write-Host ('包：' + $target)
Write-Host ('大小：' + (Get-Item -LiteralPath $target).Length + ' 字节（未签名，仅用于模拟器）')
Write-Host '成员：'
foreach ($entry in $entries) {
  Write-Host ('  ' + $entry.Name + ' ' + $entry.Length)
}
Write-Host '说明：替身内核不连接任何服务器、不渲染画面；场景由目标 ID 的首位数字选择，'
Write-Host '      见 tools\emu\EmuKernel.ets 顶部说明。'
