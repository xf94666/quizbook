param(
  [switch]$SkipBuild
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

$isccCandidates = @(
  (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
  'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
  'C:\Program Files\Inno Setup 6\ISCC.exe'
)
$iscc = $isccCandidates |
  Where-Object { Test-Path -LiteralPath $_ } |
  Select-Object -First 1
if (-not $iscc) {
  throw 'Inno Setup not found. Install it with: winget install --id JRSoftware.InnoSetup -e --scope user'
}

if (-not $SkipBuild) {
  Write-Host '== flutter build windows --release =='
  & $flutter build windows --release --no-pub
  if ($LASTEXITCODE -ne 0) {
    throw "Windows build failed (exit $LASTEXITCODE)"
  }
}

$iss = Join-Path $root 'windows\installer\quizbook.iss'
Write-Host '== Inno Setup compile =='
& $iscc $iss
if ($LASTEXITCODE -ne 0) {
  throw "Installer compile failed (exit $LASTEXITCODE)"
}

$setup = Join-Path $root 'dist\8.3.2\QuizBook-8.3.2-Windows-Setup.exe'
if (-not (Test-Path -LiteralPath $setup)) {
  throw "Installer not found: $setup"
}
$sizeMb = [math]::Round((Get-Item -LiteralPath $setup).Length / 1MB, 2)
$hash = (Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "Setup OK: $setup ($sizeMb MB, sha256=$hash)"
