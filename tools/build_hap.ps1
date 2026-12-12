# Builds the debug HAP of lingqiRemote with the DevEco Studio toolchain.
#
# With a signing config in build-profile.json5 the result is a signed HAP that can be
# installed on a phone. Without one the result is unsigned and cannot be installed.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_hap.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_hap.ps1 -DevEcoHome "D:\Program Files\Huawei\DevEco Studio"

param(
  [string]$DevEcoHome = $env:DEVECO_STUDIO_HOME,
  [ValidateSet('debug', 'release')]
  [string]$BuildMode = 'debug'
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($DevEcoHome)) {
  $DevEcoHome = 'D:\Program Files\Huawei\DevEco Studio'
}

$hvigorw = Join-Path $DevEcoHome 'tools\hvigor\bin\hvigorw.bat'
if (-not (Test-Path -LiteralPath $hvigorw)) {
  throw "DevEco Studio was not found at $DevEcoHome. Pass -DevEcoHome."
}

$projectRoot = Split-Path -Parent $PSScriptRoot
$env:DEVECO_SDK_HOME = Join-Path $DevEcoHome 'sdk'
$env:JAVA_HOME = Join-Path $DevEcoHome 'jbr'
$env:NODE_HOME = Join-Path $DevEcoHome 'tools\node'
$env:PATH = "$env:NODE_HOME;$env:JAVA_HOME\bin;$env:PATH"

Push-Location $projectRoot
try {
  if (-not (Test-Path -LiteralPath 'oh_modules')) {
    & (Join-Path $DevEcoHome 'tools\ohpm\bin\ohpm.bat') install
    if ($LASTEXITCODE -ne 0) {
      throw "ohpm install failed with exit code $LASTEXITCODE"
    }
  }

  & $hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=$BuildMode
  if ($LASTEXITCODE -ne 0) {
    throw "hvigor build failed with exit code $LASTEXITCODE"
  }

  $haps = @(Get-ChildItem -Path 'entry\build\default\outputs' -Filter '*.hap' -Recurse |
    Sort-Object LastWriteTime -Descending)
  if ($haps.Count -eq 0) {
    throw 'No HAP was found under entry\build\default\outputs.'
  }
  foreach ($item in $haps) {
    Write-Host ("HAP: {0} ({1:N0} bytes)" -f $item.FullName, $item.Length)
  }

  $signed = $haps | Where-Object { $_.Name -like '*signed*' -and $_.Name -notlike '*unsigned*' } | Select-Object -First 1
  if (-not $signed) {
    Write-Host 'State: unsigned. It cannot be installed on a phone until signing is configured.'
    return
  }

  # The certificate chain and the profile are written to a temporary directory only:
  # they carry device and bundle bindings and must not enter the repository.
  $verifyDir = Join-Path $env:TEMP 'lingqiRemote-verify'
  New-Item -ItemType Directory -Force -Path $verifyDir | Out-Null
  & (Join-Path $DevEcoHome 'jbr\bin\java.exe') -jar `
    (Join-Path $DevEcoHome 'sdk\default\openharmony\toolchains\lib\hap-sign-tool.jar') `
    verify-app -inFile $signed.FullName `
    -outCertChain (Join-Path $verifyDir 'certChain.cer') `
    -outProfile (Join-Path $verifyDir 'profile.p7b')
  if ($LASTEXITCODE -ne 0) {
    throw "Signature verification failed with exit code $LASTEXITCODE"
  }
  Write-Host 'State: signed, verification passed.'
}
finally {
  Pop-Location
}
