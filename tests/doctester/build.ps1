# 编译一个「假的外部应用」APK，用来在模拟器里验证 content:// 通路。
# 不需要资源文件，纯代码 + manifest。
param([switch]$Install, [string]$Serial = 'emulator-5554')

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$build = Join-Path $root '.build'
$out = Join-Path $root 'dist'

function Resolve-Sdk {
  $cands = @()
  if ($env:ANDROID_HOME) { $cands += $env:ANDROID_HOME }
  if ($env:ANDROID_SDK_ROOT) { $cands += $env:ANDROID_SDK_ROOT }
  $cands += 'D:\Code\Develop\AndroidSdk'
  foreach ($c in $cands) {
    if ($c -and (Test-Path $c)) {
      $a = Get-ChildItem $c -Recurse -Filter 'aapt2.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($a) { return $c }
    }
  }
  throw '找不到 Android SDK（aapt2）'
}

$sdk = Resolve-Sdk
$aapt2 = (Get-ChildItem $sdk -Recurse -Filter 'aapt2.exe' | Sort-Object FullName -Descending | Select-Object -First 1).FullName
$btDir = Split-Path $aapt2 -Parent
$d8 = Join-Path $btDir 'd8.bat'
$zipalign = Join-Path $btDir 'zipalign.exe'
$apksigner = Join-Path $btDir 'apksigner.bat'
$androidJar = (Get-ChildItem $sdk -Recurse -Filter 'android.jar' -ErrorAction SilentlyContinue |
  Sort-Object FullName -Descending | Select-Object -First 1).FullName

if (Test-Path $build) { Remove-Item $build -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $build 'classes'), (Join-Path $build 'dex'), $out | Out-Null

& $aapt2 link -o (Join-Path $build 'unsigned.apk') -I $androidJar --manifest (Join-Path $root 'AndroidManifest.xml') --auto-add-overlay
if ($LASTEXITCODE -ne 0) { throw 'aapt2 link 失败' }

$sources = Get-ChildItem (Join-Path $root 'src') -Recurse -Filter *.java | Select-Object -ExpandProperty FullName
& javac -source 8 -target 8 -encoding UTF-8 -classpath $androidJar -d (Join-Path $build 'classes') $sources
if ($LASTEXITCODE -ne 0) { throw 'javac 失败' }

& jar cf (Join-Path $build 'classes.jar') -C (Join-Path $build 'classes') .
& cmd /c "`"$d8`" --release --min-api 24 --lib `"$androidJar`" --output `"$build\dex`" `"$build\classes.jar`""
if ($LASTEXITCODE -ne 0) { throw 'd8 失败' }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$apkPath = Join-Path $build 'unsigned.apk'
$zip = [System.IO.Compression.ZipFile]::Open($apkPath, 'Update')
$existing = $zip.GetEntry('classes.dex')
if ($existing) { $existing.Delete() }
$entry = $zip.CreateEntry('classes.dex', [System.IO.Compression.CompressionLevel]::Optimal)
$dex = [System.IO.File]::ReadAllBytes((Join-Path $build 'dex\classes.dex'))
$s = $entry.Open(); $s.Write($dex, 0, $dex.Length); $s.Dispose()
$zip.Dispose()

& $zipalign -f 4 $apkPath (Join-Path $build 'aligned.apk')
if ($LASTEXITCODE -ne 0) { throw 'zipalign 失败' }

$ks = Join-Path (Split-Path $root -Parent | Split-Path -Parent) 'android\.build\quizbook.keystore'
if (-not (Test-Path $ks)) {
  & keytool -genkeypair -keystore $ks -alias quizbook -keyalg RSA -keysize 2048 -validity 10950 `
    -storepass quizbook -keypass quizbook -dname "CN=QuizBook, O=Local, C=CN"
}
$apk = Join-Path $out 'doctester.apk'
& cmd /c "`"$apksigner`" sign --ks `"$ks`" --ks-key-alias quizbook --ks-pass pass:quizbook --key-pass pass:quizbook --out `"$apk`" `"$(Join-Path $build 'aligned.apk')`""
if ($LASTEXITCODE -ne 0) { throw 'apksigner 失败' }

Write-Host "完成：$apk（$([math]::Round((Get-Item $apk).Length/1KB)) KB）"

if ($Install) {
  $adb = Join-Path $sdk 'platform-tools\adb.exe'
  & $adb -s $Serial install -r $apk
}
