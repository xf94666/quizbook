# 把 web/ 打进极简 WebView 壳，产出可安装 APK。
# 依赖：JDK 17（javac / keytool 在 PATH），Android SDK（aapt2 / d8 / zipalign / apksigner / android.jar）
# 发布构建：pwsh -NoProfile -File android\build.ps1 -Keystore <原始keystore> -ExpectedCertSha256 <证书SHA-256>
# 本地开发：pwsh -NoProfile -File android\build.ps1 -AllowGenerateKeystore

param(
  [switch]$Install,
  [string]$Serial = '',
  [string]$Keystore = '',
  [string]$ExpectedCertSha256 = '',
  [switch]$AllowGenerateKeystore
)

if ($PSVersionTable.PSVersion.Major -lt 7) {
  throw 'android\build.ps1 需要 PowerShell 7 (pwsh) 运行；不要用 Windows PowerShell 5.1。'
}

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$proj = Split-Path $root -Parent
$build = Join-Path $root '.build'
$gen = Join-Path $build 'gen'
$out = Join-Path $root 'dist'
$web = Join-Path $proj 'web'

function Normalize-Sha256([string]$value) {
  return (($value -replace '[^0-9a-fA-F]', '').ToUpperInvariant())
}

$expectedCert = if ($ExpectedCertSha256) { $ExpectedCertSha256 } elseif ($env:QUIZBOOK_ANDROID_CERT_SHA256) { $env:QUIZBOOK_ANDROID_CERT_SHA256 } else { '' }
if (-not $expectedCert -and -not $AllowGenerateKeystore) {
  throw '缺少 -ExpectedCertSha256（或环境变量 QUIZBOOK_ANDROID_CERT_SHA256）：发布构建必须校验 APK 签名证书指纹。仅本地开发可显式传入 -AllowGenerateKeystore。'
}
$ks = if ($Keystore) { [System.IO.Path]::GetFullPath($Keystore) } else { Join-Path $build 'quizbook.keystore' }
if (-not (Test-Path -LiteralPath $ks)) {
  if (-not $AllowGenerateKeystore) {
    throw "找不到 keystore：$ks。发布构建请用 -Keystore 指向原始发布 keystore；仅本地开发可加 -AllowGenerateKeystore 生成新密钥（新密钥签出的 APK 不能覆盖安装旧版）。"
  }
  New-Item -ItemType Directory -Force -Path (Split-Path -LiteralPath $ks -Parent) | Out-Null
  & keytool -genkeypair -keystore $ks -alias quizbook -keyalg RSA -keysize 2048 -validity 10950 `
    -storepass quizbook -keypass quizbook -dname "CN=QuizBook, O=Local, C=CN"
  if ($LASTEXITCODE -ne 0) { throw 'keystore 生成失败' }
}

function Resolve-Sdk {
  $cands = @()
  if ($env:ANDROID_HOME) { $cands += $env:ANDROID_HOME }
  if ($env:ANDROID_SDK_ROOT) { $cands += $env:ANDROID_SDK_ROOT }
  $cands += 'D:\Code\Develop\AndroidSdk'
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

Write-Host "> SDK: $sdk"
Write-Host '> 准备资源'
if (Test-Path $gen) { Remove-Item $gen -Recurse -Force }
New-Item -ItemType Directory -Force -Path $gen, (Join-Path $gen 'assets'), (Join-Path $gen 'classes'), (Join-Path $gen 'dex'), $out | Out-Null

Copy-Item (Join-Path $web '*') -Destination (Join-Path $gen 'assets') -Recurse -Force
$serverTxt = Join-Path $root 'server.txt'
if (Test-Path $serverTxt) {
  Copy-Item $serverTxt (Join-Path $gen 'assets\server.txt') -Force
} else {
  Set-Content -LiteralPath (Join-Path $gen 'assets\server.txt') -Value 'http://127.0.0.1:8730' -Encoding UTF8 -NoNewline
}

# 自签证书：有就内置，App 只信任这一张（证书固定）
$certSrc = Join-Path $root 'server-cert.cer'
if (Test-Path $certSrc) {
  Copy-Item $certSrc (Join-Path $gen 'assets\server-cert.cer') -Force
  Write-Host '> 已内置服务器证书（https 证书固定）'
}

Write-Host '> aapt2 compile'
& $aapt2 compile --dir (Join-Path $root 'res') -o (Join-Path $gen 'res.zip')
if ($LASTEXITCODE -ne 0) { throw 'aapt2 compile 失败' }

$vf = Join-Path $root 'version.txt'
if (-not (Test-Path $vf)) { Set-Content -LiteralPath $vf -Value '0.0.1' -Encoding UTF8 -NoNewline }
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

# aapt2 在 Windows 上会把 -A 的目录分隔符写成反斜杠，WebView 的 assets.open("css/app.css") 就找不到。
# 这里手工把 assets 按正斜杠写进 APK。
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
Add-Type -AssemblyName System.IO.Compression.FileSystem
$apkPath = Join-Path $gen 'unsigned.apk'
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
$apk = Join-Path $out 'quizbook.apk'
& cmd /c "`"$apksigner`" sign --ks `"$ks`" --ks-key-alias quizbook --ks-pass pass:quizbook --key-pass pass:quizbook --out `"$apk`" `"$(Join-Path $gen 'aligned.apk')`""
if ($LASTEXITCODE -ne 0) { throw 'apksigner 失败' }
if ($expectedCert) {
  $verifyOut = (& $apksigner verify --print-certs $apk 2>&1 | Out-String)
  if ($LASTEXITCODE -ne 0) {
    Remove-Item -LiteralPath $apk -Force -ErrorAction SilentlyContinue
    throw "签名校验失败：$verifyOut"
  }
  $digestMatch = [regex]::Match($verifyOut, 'certificate SHA-256 digest:\s*([0-9a-fA-F:]+)')
  if (-not $digestMatch.Success) {
    Remove-Item -LiteralPath $apk -Force -ErrorAction SilentlyContinue
    throw '无法从 apksigner 输出读取签名证书 SHA-256'
  }
  $actualCert = Normalize-Sha256 $digestMatch.Groups[1].Value
  $wantedCert = Normalize-Sha256 $expectedCert
  if ($actualCert -ne $wantedCert) {
    Remove-Item -LiteralPath $apk -Force -ErrorAction SilentlyContinue
    throw "APK 签名证书指纹不匹配：期望 $wantedCert，实际 $actualCert"
  }
  Write-Host "> 已校验签名证书 SHA-256：$actualCert"
} else {
  Write-Warning '本地开发构建：未提供 -ExpectedCertSha256，跳过签名证书指纹校验'
}

$size = [math]::Round((Get-Item $apk).Length / 1KB)
Write-Host "完成：$apk（$size KB，版本 $versionName / $verCode）"

if ($Install) {
  $adb = Join-Path $sdk 'platform-tools\adb.exe'
  if (-not (Test-Path $adb)) { throw "找不到 adb：$adb" }
  if ($Serial) { & $adb -s $Serial install -r $apk } else { & $adb install -r $apk }
}
