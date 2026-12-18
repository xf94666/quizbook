# 生成「深色底 + 暖橙/琥珀钥匙」启动图标：各密度 mipmap 与 512 主图。
Add-Type -AssemblyName System.Drawing

$ErrorActionPreference = 'Stop'
$androidDir = Split-Path $PSScriptRoot -Parent
$resDir = Join-Path $androidDir 'res'

function New-IconBitmap([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    # 深色圆角背景（轻微竖向渐变）
    $pad = [int]($size * 0.04)
    $radius = [int]($size * 0.20)
    $side = $size - 2 * $pad
    $rect = New-Object System.Drawing.Rectangle($pad, $pad, $side, $side)
    $d = $radius * 2
    $bgPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $bgPath.AddArc($rect.X, $rect.Y, $d, $d, 180, 90)
    $bgPath.AddArc($rect.Right - $d, $rect.Y, $d, $d, 270, 90)
    $bgPath.AddArc($rect.Right - $d, $rect.Bottom - $d, $d, $d, 0, 90)
    $bgPath.AddArc($rect.X, $rect.Bottom - $d, $d, $d, 90, 90)
    $bgPath.CloseFigure()
    $bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        $rect,
        [System.Drawing.Color]::FromArgb(255, 20, 28, 38),
        [System.Drawing.Color]::FromArgb(255, 11, 17, 24),
        90)
    $g.FillPath($bgBrush, $bgPath)

    # 钥匙渐变：琥珀 -> 橙
    $keyRect = New-Object System.Drawing.Rectangle(
        [int]($size * 0.16), [int]($size * 0.28),
        [int]($size * 0.68), [int]($size * 0.44))
    $keyBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        $keyRect,
        [System.Drawing.Color]::FromArgb(255, 245, 166, 35),
        [System.Drawing.Color]::FromArgb(255, 255, 122, 26),
        45)

    $cx = $size * 0.38
    $cy = $size * 0.50
    $bowR = $size * 0.17
    $holeR = $size * 0.075

    # 钥匙头（圆环）
    $g.FillEllipse($keyBrush, [float]($cx - $bowR), [float]($cy - $bowR),
        [float](2 * $bowR), [float](2 * $bowR))

    # 钥匙杆
    $shaftY = [int]($cy - $size * 0.055)
    $shaftH = [int]($size * 0.11)
    $g.FillRectangle($keyBrush, [int]($cx + $bowR * 0.55), $shaftY,
        [int]($size * 0.42), $shaftH)

    # 钥匙齿
    $g.FillRectangle($keyBrush, [int]($size * 0.66), $shaftY + $shaftH,
        [int]($size * 0.06), [int]($size * 0.09))
    $g.FillRectangle($keyBrush, [int]($size * 0.75), $shaftY + $shaftH,
        [int]($size * 0.06), [int]($size * 0.07))

    # 钥匙孔（挖空成背景色）
    $holeBrush = New-Object System.Drawing.SolidBrush(
        [System.Drawing.Color]::FromArgb(255, 11, 17, 24))
    $g.FillEllipse($holeBrush, [float]($cx - $holeR), [float]($cy - $holeR),
        [float](2 * $holeR), [float](2 * $holeR))

    $g.Dispose()
    return $bmp
}

$densities = @{
    'mdpi'    = 48
    'hdpi'    = 72
    'xhdpi'   = 96
    'xxhdpi'  = 144
    'xxxhdpi' = 192
}

foreach ($name in $densities.Keys) {
    $size = $densities[$name]
    $dir = Join-Path $resDir ("mipmap-" + $name)
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $bmp = New-IconBitmap $size
    $out = Join-Path $dir 'ic_launcher.png'
    $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "> $out ($size px)"
}

# 512 主图（商店物料）
$master = New-IconBitmap 512
$masterOut = Join-Path $PSScriptRoot 'ic_launcher-512.png'
$master.Save($masterOut, [System.Drawing.Imaging.ImageFormat]::Png)
$master.Dispose()
Write-Host "> $masterOut"
