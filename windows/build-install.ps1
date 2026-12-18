# 构建并安装 QuizBook Windows 桌面版 + 反馈 CLI，并生成 dist\QuizBook-Windows.zip
# 用法： powershell -ExecutionPolicy Bypass -File windows\build-install.ps1
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$InstallRoot = Join-Path $env:LOCALAPPDATA 'Programs\QuizBook'
$AppDir = Join-Path $InstallRoot 'app'
$BinDir = Join-Path $InstallRoot 'bin'
$NodeDir = Join-Path $InstallRoot 'node'
$DistDir = Join-Path $Root 'dist'
$StageDir = Join-Path $DistDir 'stage'
$StageApp = Join-Path $StageDir 'QuizBook'

$nodeCandidates = @(
  $env:QUIZBOOK_NODE_EXE,
  'C:\Users\lenovo\.workbuddy\binaries\node\versions\22.22.2-6\node.exe',
  (Get-Command node -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue)
) | Where-Object { $_ -and (Test-Path $_) }
$nodeExe = $nodeCandidates | Select-Object -First 1
if (-not $nodeExe) { throw '找不到 node.exe，请设置 QUIZBOOK_NODE_EXE' }
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw '找不到 csc.exe' }

Write-Host "Node: $nodeExe"
Write-Host "安装到: $InstallRoot"

New-Item -ItemType Directory -Force -Path $AppDir, $BinDir, $NodeDir, $DistDir | Out-Null
foreach ($d in @('web')) {
  $target = Join-Path $AppDir $d
  if (Test-Path $target) { Remove-Item -Recurse -Force $target }
  Copy-Item -Recurse (Join-Path $Root $d) $target
}
# server 不带 certs（本地桌面版走 QUIZBOOK_NO_TLS=1，不需要服务器私钥）
$serverTarget = Join-Path $AppDir 'server'
if (Test-Path $serverTarget) { Remove-Item -Recurse -Force $serverTarget }
New-Item -ItemType Directory -Force -Path $serverTarget | Out-Null
Get-ChildItem (Join-Path $Root 'server') -Force | Where-Object { $_.Name -ne 'certs' } | ForEach-Object {
  Copy-Item -Recurse $_.FullName $serverTarget
}
New-Item -ItemType Directory -Force -Path (Join-Path $AppDir 'tools') | Out-Null
Copy-Item (Join-Path $Root 'tools\admin.mjs') (Join-Path $AppDir 'tools\admin.mjs') -Force
Copy-Item (Join-Path $Root 'tools\feedback.mjs') (Join-Path $AppDir 'tools\feedback.mjs') -Force
Copy-Item (Join-Path $PSScriptRoot 'apply-update.ps1') (Join-Path $AppDir 'tools\apply-update.ps1') -Force
Copy-Item (Join-Path $Root 'android\version.txt') (Join-Path $AppDir 'version.txt') -Force
Copy-Item $nodeExe (Join-Path $AppDir 'node.exe') -Force
Copy-Item $nodeExe (Join-Path $NodeDir 'node.exe') -Force
# 桌面版连接自签证书的远端服务器时用来固定证书（只含公钥证书，不含私钥）
$certTarget = Join-Path $AppDir 'server-cert.cer'
if (Test-Path $certTarget) { Remove-Item -Force $certTarget }
$certSource = Join-Path $Root 'android\server-cert.cer'
if (Test-Path $certSource) {
  Copy-Item $certSource $certTarget -Force
  Write-Host '已内置服务器证书: server-cert.cer'
} else {
  Write-Warning '未找到 android\server-cert.cer，桌面版将无法连接使用该自签证书的服务器'
}

& $csc /nologo /target:winexe /r:System.Windows.Forms.dll "/out:$(Join-Path $AppDir 'QuizBook.exe')" (Join-Path $PSScriptRoot 'launcher.cs')
if ($LASTEXITCODE -ne 0) { throw '编译 QuizBook.exe 失败' }

Copy-Item (Join-Path $Root 'tools\feedback.mjs') (Join-Path $BinDir 'feedback.mjs') -Force
$cmdContent = "@echo off`r`n`"%~dp0..\node\node.exe`" `"%~dp0feedback.mjs`" %*`r`n"
Set-Content -Path (Join-Path $BinDir 'quizbook-feedback.cmd') -Value $cmdContent -Encoding ASCII -NoNewline

# 把 bin 加进用户 PATH
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (-not $userPath) { $userPath = '' }
$parts = $userPath -split ';' | Where-Object { $_ }
if ($parts -notcontains $BinDir) {
  $newPath = (($parts + $BinDir) -join ';')
  [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
  Write-Host "已把 $BinDir 加入用户 PATH（新开的终端生效）"
}

# 桌面 / 开始菜单快捷方式
$shell = New-Object -ComObject WScript.Shell
$desktop = [Environment]::GetFolderPath('Desktop')
$startMenu = Join-Path ([Environment]::GetFolderPath('Programs')) 'QuizBook'
New-Item -ItemType Directory -Force -Path $startMenu | Out-Null
foreach ($lnkPath in @((Join-Path $desktop 'QuizBook.lnk'), (Join-Path $startMenu 'QuizBook.lnk'))) {
  $sc = $shell.CreateShortcut($lnkPath)
  $sc.TargetPath = Join-Path $AppDir 'QuizBook.exe'
  $sc.WorkingDirectory = $AppDir
  $sc.Description = 'QuizBook 桌面版'
  $sc.Save()
}
Write-Host '已创建桌面和开始菜单快捷方式'

# 生成 zip 包
if (Test-Path $StageDir) { Remove-Item -Recurse -Force $StageDir }
New-Item -ItemType Directory -Force -Path $StageApp | Out-Null
Copy-Item -Recurse (Join-Path $AppDir '*') $StageApp
New-Item -ItemType Directory -Force -Path (Join-Path $StageApp 'bin'), (Join-Path $StageApp 'node') | Out-Null
Copy-Item (Join-Path $BinDir '*') (Join-Path $StageApp 'bin')
Copy-Item (Join-Path $NodeDir 'node.exe') (Join-Path $StageApp 'node')
$zip = Join-Path $DistDir 'QuizBook-Windows.zip'
if (Test-Path $zip) { Remove-Item -Force $zip }
Compress-Archive -Path $StageApp -DestinationPath $zip
Remove-Item -Recurse -Force $StageDir
Write-Host "打包完成: $zip ($([Math]::Round((Get-Item $zip).Length / 1MB, 1)) MB)"
Write-Host ''
Write-Host '使用：桌面「QuizBook」；CLI 新开终端运行 quizbook-feedback --help（首次先 login 管理员账号）'