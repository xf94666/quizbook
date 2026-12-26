param(
  [switch]$BuildApk,
  [switch]$BuildEmulator,
  [switch]$BuildWindows
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$sdkBat = Join-Path $root '..\.local\flutter-sdk\bin\flutter.bat'
if (Test-Path -LiteralPath $sdkBat) {
  $flutter = (Resolve-Path -LiteralPath $sdkBat).Path
} else {
  $flutter = 'flutter.bat'
}

function Invoke-Flutter {
  param(
    [Parameter(Mandatory = $true)][string]$Label,
    [Parameter(Mandatory = $true)][string[]]$Arguments
  )
  Write-Host "== $Label =="
  & $flutter @Arguments
  if ($LASTEXITCODE -ne 0) {
    throw "FAILED: $Label (exit $LASTEXITCODE)"
  }
}

function Assert-ApkAbi {
  param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$ExpectedAbi
  )
  if (-not (Test-Path -LiteralPath $Path)) {
    throw "APK not found: $Path"
  }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
  try {
    $abis = @($zip.Entries |
      Where-Object {
        $_.FullName -match '^lib/([^/]+)/(libflutter|libapp|libsqlite3)\.so$'
      } |
      ForEach-Object { ($_.FullName -split '/')[1] } |
      Sort-Object -Unique)
    if ($abis.Count -ne 1 -or $abis[0] -ne $ExpectedAbi) {
      throw "APK ABI mismatch: expected only $ExpectedAbi, got $($abis -join ', ')"
    }
  } finally {
    $zip.Dispose()
  }
  $file = Get-Item -LiteralPath $Path
  $sizeMb = [math]::Round($file.Length / 1MB, 2)
  $hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
  Write-Host "APK OK: $ExpectedAbi, $sizeMb MB, sha256=$hash"
}

Invoke-Flutter 'flutter analyze' @('analyze', '--no-pub')
Invoke-Flutter 'flutter test' @('test', '--no-pub')
Write-Host 'Core verification passed.'

if ($BuildApk) {
  Invoke-Flutter 'Android arm64 release build' @(
    'build', 'apk', '--release', '--target-platform', 'android-arm64'
  )
  Assert-ApkAbi `
    -Path (Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk') `
    -ExpectedAbi 'arm64-v8a'
}

if ($BuildEmulator) {
  Invoke-Flutter 'Android x86_64 emulator release build' @(
    'build', 'apk', '--release', '--target-platform', 'android-x64'
  )
  Assert-ApkAbi `
    -Path (Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk') `
    -ExpectedAbi 'x86_64'
}

if ($BuildWindows) {
  Invoke-Flutter 'Windows debug build' @(
    'build', 'windows', '--debug', '--no-pub'
  )
}

Write-Host 'VERIFY OK'
