$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot

function Write-Mark([string] $Path, [int] $Size) {
    $bitmap = [Drawing.Bitmap]::new($Size, $Size, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $drawing = [Drawing.Graphics]::FromImage($bitmap)
    $navy = [Drawing.ColorTranslator]::FromHtml('#19344D')
    $accent = [Drawing.ColorTranslator]::FromHtml('#84D6E8')
    $fill = [Drawing.SolidBrush]::new($accent)
    $ink = [Drawing.SolidBrush]::new($navy)
    try {
        $drawing.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $drawing.Clear($navy)
        $drawing.ScaleTransform($Size / 108.0, $Size / 108.0)
        [Drawing.PointF[]] $case = @(
            [Drawing.PointF]::new(34,36), [Drawing.PointF]::new(74,36),
            [Drawing.PointF]::new(79,41), [Drawing.PointF]::new(79,65),
            [Drawing.PointF]::new(74,70), [Drawing.PointF]::new(51,70),
            [Drawing.PointF]::new(40,79), [Drawing.PointF]::new(40,70),
            [Drawing.PointF]::new(34,70), [Drawing.PointF]::new(29,65),
            [Drawing.PointF]::new(29,41)
        )
        $drawing.FillPolygon($fill, $case)
        $drawing.FillRectangle($ink, 41, 46, 27, 5)
        $drawing.FillRectangle($ink, 41, 56, 19, 5)
        $bitmap.Save($Path, [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $ink.Dispose()
        $fill.Dispose()
        $drawing.Dispose()
        $bitmap.Dispose()
    }
}

$densities = @{ mdpi=48; hdpi=72; xhdpi=96; xxhdpi=144; xxxhdpi=192 }
foreach ($density in $densities.Keys) {
    Write-Mark (Join-Path $root "android/app/src/main/res/mipmap-$density/ic_launcher.png") $densities[$density]
}
$ios = Join-Path $root 'ios/Runner/Assets.xcassets'
$icons = Join-Path $ios 'AppIcon.appiconset'
$spec = Get-Content -Raw -LiteralPath (Join-Path $icons 'Contents.json') | ConvertFrom-Json
foreach ($entry in $spec.images) {
    if ($entry.filename -match '^Icon-App-[0-9.]+x[0-9.]+@[123]x\.png$') {
        $logical = [double]($entry.size.Split('x')[0])
        $scale = [int]$entry.scale.TrimEnd('x')
        Write-Mark (Join-Path $icons $entry.filename) ([int]($logical * $scale))
    }
}
$launch = Join-Path $ios 'LaunchImage.imageset'
Write-Mark (Join-Path $launch 'LaunchImage.png') 108
Write-Mark (Join-Path $launch 'LaunchImage@2x.png') 216
Write-Mark (Join-Path $launch 'LaunchImage@3x.png') 324
