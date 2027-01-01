param(
  [string]$ReleaseDir = ''
)

# 校验 Windows release 目录能否作为可发布的包：
# Flutter 的 Dart 插件（shared_preferences / path_provider / package_info_plus 等）
# 依赖生成的 dart_plugin_registrant.dart 注册；一旦 AOT 产物缺了注册，
# 应用启动会在 SharedPreferences.getInstance() 抛 MissingPluginException。
# 2026-12-30 的 8.7.0 Windows 包即因此启动失败，故发布前强制检查。

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $ReleaseDir) {
  $ReleaseDir = Join-Path $root 'build\windows\x64\runner\Release'
}

if (-not (Test-Path -LiteralPath $ReleaseDir)) {
  throw "Windows release 目录不存在：$ReleaseDir"
}

$requiredFiles = @(
  'slipbook.exe',
  'flutter_windows.dll',
  'dartjni.dll',
  'sqlite3.dll',
  'desktop_drop_plugin.dll',
  'file_selector_windows_plugin.dll',
  'url_launcher_windows_plugin.dll',
  'data\app.so',
  'data\icudtl.dat',
  'data\flutter_assets\AssetManifest.bin'
)
foreach ($relative in $requiredFiles) {
  $path = Join-Path $ReleaseDir $relative
  if (-not (Test-Path -LiteralPath $path)) {
    throw "Windows release 缺少文件：$relative（$ReleaseDir）"
  }
}

$appSo = Join-Path $ReleaseDir 'data\app.so'
$bytes = [System.IO.File]::ReadAllBytes($appSo)
$text = [System.Text.Encoding]::UTF8.GetString($bytes)
$symbols = @('SharedPreferencesWindows', 'FileSelectorWindows', 'registerWith')
$missing = @($symbols | Where-Object { -not $text.Contains($_) })
if ($missing.Count -gt 0) {
  throw ("Windows 发布包缺少 Dart 插件注册（app.so 找不到：{0}）。" -f ($missing -join ', ')) +
    "请清理 .dart_tool\flutter_build 和 build\windows 后重新执行 flutter pub get 与 flutter build windows --release，不要复用旧构建产物。"
}

$sizeMb = [math]::Round((Get-Item -LiteralPath $appSo).Length / 1MB, 2)
Write-Host "Windows bundle OK: $ReleaseDir（app.so $sizeMb MB，Dart 插件注册完整）"
