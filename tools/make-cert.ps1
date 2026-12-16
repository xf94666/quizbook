# 生成自签服务器证书：Node 用 PEM，Android 用 DER（打进 assets 做证书固定）。
# 用法：pwsh -NoProfile -File tools\make-cert.ps1 -Ip 203.0.113.10
# 不需要域名；证书里的 SAN 填服务器 IP，App 只信任这一张。

param(
  [Parameter(Mandatory = $true)][string]$Ip,
  [int]$Days = 3650
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$certDir = Join-Path $root 'server\certs'
$cerOut = Join-Path $root 'android\server-cert.cer'

$ipObj = $null
if (-not [System.Net.IPAddress]::TryParse($Ip, [ref]$ipObj)) { throw "不是合法的 IP：$Ip" }

$rsa = [System.Security.Cryptography.RSA]::Create(2048)
try {
  $req = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
    'CN=QuizBook',
    $rsa,
    [System.Security.Cryptography.HashAlgorithmName]::SHA256,
    [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)

  $san = [System.Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
  $san.AddIpAddress($ipObj)
  $san.AddDnsName('localhost')
  $req.CertificateExtensions.Add($san.Build())
  $req.CertificateExtensions.Add(
    [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false, $false, 0, $true))
  $req.CertificateExtensions.Add(
    [System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new(
      [System.Security.Cryptography.X509Certificates.X509KeyUsageFlags]'DigitalSignature, KeyEncipherment', $true))

  $eku = [System.Security.Cryptography.OidCollection]::new()
  [void]$eku.Add([System.Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.1'))
  $req.CertificateExtensions.Add(
    [System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($eku, $false))

  $cert = $req.CreateSelfSigned(
    [DateTimeOffset]::UtcNow.AddDays(-1),
    [DateTimeOffset]::UtcNow.AddDays($Days))

  New-Item -ItemType Directory -Force -Path $certDir | Out-Null
  $nl = "`n"
  $b64 = [System.Base64FormattingOptions]::InsertLineBreaks
  $certPem = '-----BEGIN CERTIFICATE-----' + $nl +
    [Convert]::ToBase64String($cert.RawData, $b64) + $nl + '-----END CERTIFICATE-----' + $nl
  $keyPem = '-----BEGIN PRIVATE KEY-----' + $nl +
    [Convert]::ToBase64String($rsa.ExportPkcs8PrivateKey(), $b64) + $nl + '-----END PRIVATE KEY-----' + $nl
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText((Join-Path $certDir 'server-cert.pem'), $certPem, $utf8)
  [System.IO.File]::WriteAllText((Join-Path $certDir 'server-key.pem'), $keyPem, $utf8)
  [System.IO.File]::WriteAllBytes($cerOut, $cert.RawData)

  Write-Host "证书已生成（有效期 $Days 天，SAN: IP $Ip + localhost）："
  Write-Host '  server/certs/server-cert.pem   服务器证书（Node 自动识别）'
  Write-Host '  server/certs/server-key.pem    私钥（勿提交、勿外传）'
  Write-Host '  android/server-cert.cer        App 内置证书（打包时进 assets）'
  Write-Host ''
  Write-Host '下一步：'
  Write-Host '  1) node server/server.js        启动后自动走 https'
  Write-Host "  2) 路由器把 8730 端口映射到这台机器（有公网 IP 时）"
  Write-Host "  3) App「我的 → 账号与云同步」服务器地址填：https://${Ip}:8730"
  Write-Host '  4) 重新打包 APK，内置证书才会生效：pwsh -NoProfile -File android\build.ps1'
} finally {
  $rsa.Dispose()
}
