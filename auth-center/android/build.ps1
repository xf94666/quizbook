# 构建「统一账号」独立 WebView App，产出 dist/authcenter.apk。
# 依赖：JDK 17（javac / jar / keytool），Android SDK（aapt2 / d8 / zipalign / apksigner / android.jar）
# 用法：pwsh -NoProfile -File auth-center\android\build.ps1 [-Install] [-Serial <id>] [-Keystore <path>]
# 默认使用独立 keystore：.local\authcenter.keystore（alias authcenter，口令 authcenter）；缺失时自动生成。

param(
  [switch]$Install,
  [string]$Serial = '',
  [string]$Keystore = '',
  [switch]$AllowGenerateKeystore
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$build = Join-Path $root '.build'
$gen = Join-Path $build 'gen'
$out = Join-Path $root 'dist'

# 确保 JDK 工具在 PATH 上
if ($env:JAVA_HOME) {
  $jdkBin = Join-Path $env:JAVA_HOME 'bin'
  if (Test-Path $jdkBin) { $env:PATH = "$jdkBin;$env:PATH" }
}

function Resolve-Sdk {
  $cands = @()
  if ($env:ANDROID_HOME) { $cands += $env:ANDROID_HOME }
  if ($env:ANDROID_SDK_ROOT) { $cands += $env:ANDROID_SDK_ROOT }
  $cands += '<android-sdk>'
  $cands += (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
  foreach ($c in $cands) {
    if ($c -and (Test-Path $c) -and (Get-ChildItem $c -Recurse -Filter 'aapt2.exe' -ErrorAction SilentlyContinue | Select-Object -First 1)) { return $c }
  }
  throw '找不到 Android SDK（aapt2）。请设置 ANDROID_HOME'
}

$sdk = Resolve-Sdk
$aapt2 = (Get-ChildItem $sdk -Recurse -Filter 'aapt2.exe' | Sort-Object FullName -Descending | Select-Object -First 1).FullName
$btDir = Split-Path $aapt2 -Parent
$d8 = Join-Path $btDir 'd8.bat'
$zipalign = Join-Path $btDir 'zipalign.exe'
$apksigner = Join-Path $btDir 'apksigner.bat'
$androidJar = (Get-ChildItem $sdk -Recurse -Filter 'android.jar' -ErrorAction SilentlyContinue |
  Sort-Object FullName -Descending | Select-Object -First 1).FullName
if (-not $androidJar) { throw '找不到 platforms 下的 android.jar' }

# keystore：默认独立文件；缺失时自动生成（新独立 App）。
$defaultKs = '<keystore-dir>\authcenter.keystore'
$ks = if ($Keystore) { [System.IO.Path]::GetFullPath($Keystore) } else { $defaultKs }
if (-not (Test-Path -LiteralPath $ks)) {
  if ($Keystore -and -not $AllowGenerateKeystore) {
    throw "找不到 keystore：$ks"
  }
  New-Item -ItemType Directory -Force -Path ([System.IO.Path]::GetDirectoryName($ks)) | Out-Null
  & keytool -genkeypair -keystore $ks -alias authcenter -keyalg RSA -keysize 2048 -validity 10950 `
    -storepass authcenter -keypass authcenter -dname "CN=UnifiedAuthCenter, O=Local, C=CN"
  if ($LASTEXITCODE -ne 0) { throw 'keystore 生成失败' }
}

Write-Host "> SDK: $sdk"
Write-Host '> 准备资源'
if (Test-Path $gen) { Remove-Item $gen -Recurse -Force }
New-Item -ItemType Directory -Force -Path $gen, (Join-Path $gen 'assets'), (Join-Path $gen 'classes'), (Join-Path $gen 'dex'), $out | Out-Null

# assets：服务器地址 + 内置固定证书
$serverTxt = Join-Path $root 'server.local.txt'
if (-not (Test-Path $serverTxt)) { $serverTxt = Join-Path $root 'server.txt' }
if (Test-Path $serverTxt) {
  Copy-Item $serverTxt (Join-Path $gen 'assets\server.txt') -Force
} else {
  Set-Content -LiteralPath (Join-Path $gen 'assets\server.txt') -Value 'https://auth.example.com/auth/' -Encoding UTF8 -NoNewline
}
$certSrc = Join-Path $root 'server-cert.cer'
if (Test-Path $certSrc) {
  Copy-Item $certSrc (Join-Path $gen 'assets\server-cert.cer') -Force
  Write-Host '> 已内置服务器证书（https 证书固定）'
} else {
  Write-Warning '未找到 server-cert.cer：证书固定将不可用'
}
$offlineSrc = Join-Path $root 'assets\offline.html'
if (Test-Path $offlineSrc) {
  Copy-Item $offlineSrc (Join-Path $gen 'assets\offline.html') -Force
  Write-Host '> 已内置离线状态页'
}

Write-Host '> aapt2 compile'
& $aapt2 compile --dir (Join-Path $root 'res') -o (Join-Path $gen 'res.zip')
if ($LASTEXITCODE -ne 0) { throw 'aapt2 compile 失败' }

$vf = Join-Path $root 'version.txt'
if (-not (Test-Path $vf)) { Set-Content -LiteralPath $vf -Value '1.0.0' -Encoding UTF8 -NoNewline }
$versionName = (Get-Content -LiteralPath $vf -Raw).Trim()
$parts = @($versionName.Split('.'))
$maj = if ($parts.Length -ge 1) { [int]$parts[0] } else { 0 }
$min = if ($parts.Length -ge 2) { [int]$parts[1] } else { 0 }
$pat = if ($parts.Length -ge 3) { [int]$parts[2] } else { 0 }
$verCode = $maj * 10000 + $min * 100 + $pat
if ($verCode -le 0) { $verCode = 1 }
Write-Host "> 版本: $versionName (versionCode $verCode)"

$mfSrc = Join-Path $root 'AndroidManifest.xml'
$mfGen = Join-Path $gen 'AndroidManifest.xml'
$mf = Get-Content -LiteralPath $mfSrc -Raw
$mf = $mf -replace 'android:versionCode="\d+"', "android:versionCode=`"$verCode`""
$mf = $mf -replace 'android:versionName="[^"]*"', "android:versionName=`"$versionName`""
[System.IO.File]::WriteAllText($mfGen, $mf, (New-Object System.Text.UTF8Encoding($false)))

Write-Host '> aapt2 link'
& $aapt2 link -o (Join-Path $gen 'unsigned.apk') `
  -I $androidJar `
  --manifest $mfGen `
  -R (Join-Path $gen 'res.zip') `
  --auto-add-overlay
if ($LASTEXITCODE -ne 0) { throw 'aapt2 link 失败' }

# Windows 上 aapt2 会把 assets 分隔符写成反斜杠，这里手工按正斜杠写入 APK。
Write-Host '> 写入 assets'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$apkPath = Join-Path $gen 'unsigned.apk'
$zip = [System.IO.Compression.ZipFile]::Open($apkPath, 'Update')
foreach ($e in $zip.Entries) {
  if ($e.FullName -like 'assets*') { $e.Delete() }
}
$assetRoot = Join-Path $gen 'assets'
foreach ($f in Get-ChildItem $assetRoot -Recurse -File) {
  $rel = $f.FullName.Substring($assetRoot.Length + 1).Replace('\', '/')
  $entry = $zip.CreateEntry("assets/$rel", [System.IO.Compression.CompressionLevel]::Optimal)
  $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
  $s = $entry.Open()
  $s.Write($bytes, 0, $bytes.Length)
  $s.Dispose()
}
$zip.Dispose()

Write-Host '> javac'
$sources = Get-ChildItem (Join-Path $root 'src') -Recurse -Filter *.java | Select-Object -ExpandProperty FullName
& javac -source 8 -target 8 -encoding UTF-8 -classpath $androidJar -d (Join-Path $gen 'classes') $sources
if ($LASTEXITCODE -ne 0) { throw 'javac 失败' }

Write-Host '> d8'
& jar cf (Join-Path $gen 'classes.jar') -C (Join-Path $gen 'classes') .
& cmd /c "`"$d8`" --release --min-api 24 --lib `"$androidJar`" --output `"$gen\dex`" `"$gen\classes.jar`""
if ($LASTEXITCODE -ne 0) { throw 'd8 失败' }

Write-Host '> 把 classes.dex 塞进 APK'
$zip = [System.IO.Compression.ZipFile]::Open($apkPath, 'Update')
$existing = $zip.GetEntry('classes.dex')
if ($existing) { $existing.Delete() }
$entry = $zip.CreateEntry('classes.dex', [System.IO.Compression.CompressionLevel]::Optimal)
$dexBytes = [System.IO.File]::ReadAllBytes((Join-Path $gen 'dex\classes.dex'))
$stream = $entry.Open()
$stream.Write($dexBytes, 0, $dexBytes.Length)
$stream.Dispose()
$zip.Dispose()

Write-Host '> zipalign'
& $zipalign -f 4 $apkPath (Join-Path $gen 'aligned.apk')
if ($LASTEXITCODE -ne 0) { throw 'zipalign 失败' }

Write-Host '> 签名'
$apk = Join-Path $out 'authcenter.apk'
& cmd /c "`"$apksigner`" sign --ks `"$ks`" --ks-key-alias authcenter --ks-pass pass:authcenter --key-pass pass:authcenter --out `"$apk`" `"$(Join-Path $gen 'aligned.apk')`""
if ($LASTEXITCODE -ne 0) { throw 'apksigner 失败' }

$verifyOut = (& $apksigner verify --print-certs $apk 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0) {
  Remove-Item -LiteralPath $apk -Force -ErrorAction SilentlyContinue
  throw "签名校验失败：$verifyOut"
}
$digest = [regex]::Match($verifyOut, 'certificate SHA-256 digest:\s*([0-9a-fA-F:]+)')
if ($digest.Success) {
  Write-Host "> 签名证书 SHA-256：$($digest.Groups[1].Value)"
}

$size = [math]::Round((Get-Item $apk).Length / 1KB)
Write-Host "完成：$apk（$size KB，版本 $versionName / $verCode）"

if ($Install) {
  $adb = Join-Path $sdk 'platform-tools\adb.exe'
  if (-not (Test-Path $adb)) { throw "找不到 adb：$adb" }
  if ($Serial) { & $adb -s $Serial install -r $apk } else { & $adb install -r $apk }
}
