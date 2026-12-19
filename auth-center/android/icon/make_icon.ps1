# 生成「白色底 + 浅蓝钥匙」启动图标：各密度 mipmap 与 512 主图。
Add-Type -AssemblyName System.Drawing

$ErrorActionPreference = 'Stop'
$androidDir = Split-Path $PSScriptRoot -Parent
$resDir = Join-Path $androidDir 'res'

function New-IconBitmap([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    # 白色圆角背景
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
    $g.FillPath([System.Drawing.Brushes]::White, $bgPath)

    # 浅蓝色钥匙：整体横向范围 0.16–0.84、纵向范围 0.34–0.66，视觉中心在画布正中
    $keyRect = New-Object System.Drawing.Rectangle(
        [int]($size * 0.16), [int]($size * 0.34),
        [int]($size * 0.68), [int]($size * 0.32))
    $keyBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        $keyRect,
        [System.Drawing.Color]::FromArgb(255, 125, 211, 252),
        [System.Drawing.Color]::FromArgb(255, 56, 189, 248),
        45)

    $cx = $size * 0.32
    $cy = $size * 0.50
    $bowR = $size * 0.16
    $holeR = $size * 0.07

    # 钥匙头（圆环）
    $g.FillEllipse($keyBrush, [float]($cx - $bowR), [float]($cy - $bowR),
        [float](2 * $bowR), [float](2 * $bowR))

    # 钥匙杆（从钥匙头右侧延伸到 0.84）
    $shaftY = [float]($cy - $size * 0.05)
    $shaftH = [float]($size * 0.10)
    $shaftX = [float]($cx + $bowR * 0.6)
    $g.FillRectangle($keyBrush, $shaftX, $shaftY,
        [float]($size * 0.84 - $shaftX), $shaftH)

    # 钥匙齿
    $g.FillRectangle($keyBrush, [float]($size * 0.63), $shaftY + $shaftH,
        [float]($size * 0.05), [float]($size * 0.10))
    $g.FillRectangle($keyBrush, [float]($size * 0.73), $shaftY + $shaftH,
        [float]($size * 0.05), [float]($size * 0.075))

    # 钥匙孔（挖空成白色背景）
    $g.FillEllipse([System.Drawing.Brushes]::White, [float]($cx - $holeR), [float]($cy - $holeR),
        [float](2 * $holeR), [float](2 * $holeR))

    $keyBrush.Dispose()
    $bgPath.Dispose()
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