param(
  [Parameter(Mandatory = $true)][string]$ZipPath,
  [Parameter(Mandatory = $true)][string]$InstallDir,
  [string]$ProfileDir = '',
  [string]$ExePath = ''
)

# Called by the in-app updater: stop the old local server and dedicated browser profile,
# extract the new package over the install directory, and relaunch the app.
# User data and config live under %LOCALAPPDATA%\QuizBook and are not touched.
$ErrorActionPreference = 'Stop'
$InstallDir = [IO.Path]::GetFullPath($InstallDir)
if (-not $ExePath) { $ExePath = Join-Path $InstallDir 'QuizBook.exe' }
$logDir = Join-Path $env:LOCALAPPDATA 'QuizBook\updates'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$logFile = Join-Path $logDir 'update.log'

function Write-Log([string]$msg) {
  try {
    Add-Content -LiteralPath $logFile -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding UTF8
  } catch {}
}

function Stop-MatchingProcess([scriptblock]$match) {
  try {
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | ForEach-Object {
      if ($_.ProcessId -ne $PID) {
        try {
          if (& $match $_) { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        } catch {}
      }
    }
  } catch {}
}

try {
  Write-Log "start update zip=$ZipPath install=$InstallDir"
  if (-not (Test-Path -LiteralPath $ZipPath)) { throw 'update package missing' }
  Start-Sleep -Milliseconds 500

  # Close only Edge/Chrome windows that use this app's dedicated profile.
  if ($ProfileDir) {
    Stop-MatchingProcess {
      param($p)
      $cmd = [string]$p.CommandLine
      return $cmd -and ($cmd.IndexOf($ProfileDir, [StringComparison]::OrdinalIgnoreCase) -ge 0)
    }
  }

  # Stop the old local server / launcher inside the install directory.
  $nodeExe = Join-Path $InstallDir 'node.exe'
  Stop-MatchingProcess {
    param($p)
    $exe = [string]$p.ExecutablePath
    $cmd = [string]$p.CommandLine
    if ($exe -and ($exe -ieq $nodeExe -or $exe -ieq $ExePath)) { return $true }
    if ($cmd -and ($cmd.IndexOf($InstallDir, [StringComparison]::OrdinalIgnoreCase) -ge 0) -and
        ($cmd -match 'server[\\/]server\.js|QuizBook\.exe')) { return $true }
    return $false
  }
  Start-Sleep -Milliseconds 700

  $tmp = Join-Path $env:TEMP ('QuizBook-update-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  try {
    Expand-Archive -LiteralPath $ZipPath -DestinationPath $tmp -Force
    $src = $tmp
    $nested = Join-Path $tmp 'QuizBook'
    if (Test-Path -LiteralPath (Join-Path $nested 'QuizBook.exe')) { $src = $nested }
    foreach ($need in @('QuizBook.exe', 'server\server.js', 'web\index.html')) {
      if (-not (Test-Path -LiteralPath (Join-Path $src $need))) { throw "bad update package: missing $need" }
    }
    $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
    $rc = Start-Process -FilePath $robocopy -ArgumentList @("`"$src`"", "`"$InstallDir`"", '/E', '/IS', '/IT', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:3', '/W:1') -Wait -PassThru -WindowStyle Hidden
    if ($rc.ExitCode -ge 8) { throw "copy failed (robocopy $($rc.ExitCode))" }
  } finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }

  Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
  Write-Log 'update applied; relaunching'
  Start-Process -FilePath $ExePath -WorkingDirectory $InstallDir
} catch {
  Write-Log ("update failed: " + $_.Exception.Message)
  try {
    if (Test-Path -LiteralPath $ExePath) { Start-Process -FilePath $ExePath -WorkingDirectory $InstallDir }
  } catch {}
  exit 1
}