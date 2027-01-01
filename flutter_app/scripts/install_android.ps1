#Requires -Version 7
<#
.SYNOPSIS
  用 adb 覆盖安装SlipBook Android 包（统一安装入口，避免走文件管理器弹出确认页）。

.DESCRIPTION
  做四件事：
  1. 自动定位 adb（PATH / ANDROID_HOME / ANDROID_SDK_ROOT / 常见安装路径）；
  2. 检查设备，多设备时必须 -Serial；
  3. 检查 adb_install_need_confirm：为 1 时小米/HyperOS 每次安装都会弹「允许安装」，
     这里置 0 让确认页自行结束（可用 -KeepConfirm 跳过）；
  4. adb install -r → 校验 installerPackageName 为 null（证明是 adb 装，不是文件管理器装）
     → 默认启动应用并检查是否有 FATAL EXCEPTION / ANR。

.EXAMPLE
  pwsh -NoProfile -File scripts/install_android.ps1

.EXAMPLE
  pwsh -NoProfile -File scripts/install_android.ps1 -Apk dist/8.3.3/SlipBook-8.3.3-Android-arm64.apk -Serial 6b12428
#>
param(
  [string]$Apk,
  [string]$Serial,
  [switch]$NoLaunch,
  [switch]$KeepConfirm
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$Package = 'com.slipbook.app'
$Activity = "$Package/.MainActivity"

function Resolve-Adb {
  $candidates = @()
  $onPath = Get-Command adb -ErrorAction SilentlyContinue
  if ($onPath) { $candidates += $onPath.Source }
  if ($env:ANDROID_HOME) { $candidates += (Join-Path $env:ANDROID_HOME 'platform-tools/adb.exe') }
  if ($env:ANDROID_SDK_ROOT) { $candidates += (Join-Path $env:ANDROID_SDK_ROOT 'platform-tools/adb.exe') }
  $candidates += @(
    'D:\Code\Develop\AndroidSdk\platform-tools\adb.exe',
    (Join-Path $env:LOCALAPPDATA 'Android/Sdk/platform-tools/adb.exe')
  )
  foreach ($c in $candidates) {
    if ($c -and (Test-Path -LiteralPath $c)) { return $c }
  }
  throw 'adb 未找到：请安装 platform-tools，或设置 ANDROID_HOME，或用 -Apk 前先确认环境。'
}

if (-not $Apk) {
  $version = (Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*(\S+)' | Select-Object -First 1).Matches.Groups[1].Value
  $version = ($version -split '\+')[0]
  $Apk = Join-Path $root "dist/$version/SlipBook-$version-Android-arm64.apk"
}
if (-not (Test-Path -LiteralPath $Apk)) { throw "APK 不存在：$Apk" }
$apkPath = (Resolve-Path -LiteralPath $Apk).Path
$apkInfo = Get-Item -LiteralPath $apkPath
Write-Host "APK: $apkPath ($([math]::Round($apkInfo.Length / 1MB, 2)) MB)"

$adb = Resolve-Adb
Write-Host "adb: $adb"

$attached = @(& $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' } | ForEach-Object { ($_ -split '\t')[0] })
if ($attached.Count -eq 0) { throw '没有已授权的 Android 设备：先插线、解锁、在手机上允许 USB 调试。' }
if ($attached.Count -gt 1 -and -not $Serial) { throw "检测到多台设备（$($attached -join ', ')），请用 -Serial 指定。" }
if ($Serial -and $attached -notcontains $Serial) { throw "指定的设备 $Serial 不在线（当前：$($attached -join ', ')）。" }
$serial = if ($Serial) { $Serial } else { $attached[0] }
Write-Host "device: $serial"

$deviceArgs = @('-s', $serial)
$model = (& $adb @deviceArgs shell getprop ro.product.model).Trim()
$kind = (& $adb @deviceArgs shell getprop ro.build.characteristics).Trim()
Write-Host "model: $model ($kind)"

# 小米/HyperOS：这个开关才是「安装要不要弹确认页」的总闸。
$need = (& $adb @deviceArgs shell settings get global adb_install_need_confirm).Trim()
Write-Host "adb_install_need_confirm: $need"
if ($need -eq '1' -and -not $KeepConfirm) {
  & $adb @deviceArgs shell settings put global adb_install_need_confirm 0 | Out-Null
  $need = (& $adb @deviceArgs shell settings get global adb_install_need_confirm).Trim()
  Write-Host "  已置 0（确认页会拉起但立刻自行结束；加 -KeepConfirm 可跳过这一步）→ 现在 $need"
} elseif ($need -eq '1') {
  Write-Host '  保持 1：这次安装可能会停在「允许安装」等你点。'
}

$verify = (& $adb @deviceArgs shell settings get global verifier_verify_adb_installs).Trim()
Write-Host "verifier_verify_adb_installs: $verify"

& $adb @deviceArgs logcat -c | Out-Null
$t0 = Get-Date
# --no-streaming：小米/HyperOS 上流式安装（exec:cmd package install -S）会被安全中心的
# AdbInstallActivity 判成「用户取消」，返回 INSTALL_FAILED_USER_RESTRICTED；
# 改成先 push 再 pm install 就能正常装完。
$installOut = & $adb @deviceArgs install --no-streaming -r $apkPath 2>&1
$elapsed = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2)
Write-Host "== adb install -r（$elapsed s）=="
$installOut | ForEach-Object { Write-Host "  $_" }
if ($LASTEXITCODE -ne 0 -or ($installOut -join "`n") -notmatch 'Success') {
  throw "安装失败：$($installOut -join ' ')"
}

$installer = (& $adb @deviceArgs shell dumpsys package $Package | Select-String 'installerPackageName' | Select-Object -First 1)
$installer = if ($installer) { ($installer.ToString() -split '=', 2)[1].Trim() } else { '' }
Write-Host "installerPackageName: $installer"
if ($installer -and $installer -ne 'null') {
  Write-Host "  注意：来源是 $installer（不是 adb），这次不是通过本脚本的 adb install 装上的。"
}

if (-not $NoLaunch) {
  & $adb @deviceArgs shell am start -n $Activity | Out-Null
  Start-Sleep -Seconds 3
  $focus = (& $adb @deviceArgs shell dumpsys window | Select-String 'mCurrentFocus' | Select-Object -First 1).ToString()
  Write-Host "前台：$($focus.Trim())"
  $fatal = @(& $adb @deviceArgs logcat -d | Select-String -Pattern 'FATAL EXCEPTION|ANR in com.slipbook')
  if ($fatal.Count -gt 0) {
    $fatal | Select-Object -First 8 | ForEach-Object { Write-Host "  $_" }
    throw "启动后发现 $($fatal.Count) 条 FATAL/ANR 记录。"
  }
  Write-Host '崩溃检查：无 FATAL EXCEPTION / ANR'
}

Write-Host 'INSTALL OK'