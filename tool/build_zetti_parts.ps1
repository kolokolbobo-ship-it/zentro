# Splits the bundled 3D Zetti renders into a hand-less body layer plus two
# wrist-pivoted hand layers, so the app can wiggle the real rendered hands
# around the wrist ball without painting fake arms over the model.
# The pristine renders (zetti-cap.png / zetti-beanie.png) stay untouched.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_zetti_parts.ps1
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$branding = Join-Path $root 'assets\branding'
$fmt = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb

# Hand regions (1024x1024 space): [x0, y0, x1, y1)
$leftHand = @(300, 802, 400, 860)
$rightHand = @(620, 802, 710, 860)
# Hand sprites include the wrist ball so rotating around its center looks
# like a real ball joint; they stop above the palm so no forearm stub shows.
$leftSprite = @(315, 768, 400, 860)
$rightSprite = @(625, 768, 705, 860)

function New-TransparentBitmap([int]$w, [int]$h) {
  return [System.Drawing.Bitmap]::new($w, $h, $fmt)
}

function Copy-Rect([System.Drawing.Bitmap]$from, [System.Drawing.Bitmap]$to, [int[]]$r) {
  for ($y = $r[1]; $y -lt $r[3]; $y++) {
    for ($x = $r[0]; $x -lt $r[2]; $x++) {
      $c = $from.GetPixel($x, $y)
      if ($c.A -gt 0) { $to.SetPixel($x, $y, $c) }
    }
  }
}

function Clear-Rect([System.Drawing.Bitmap]$bmp, [int[]]$r) {
  $clear = [System.Drawing.Color]::FromArgb(0, 0, 0, 0)
  for ($y = $r[1]; $y -lt $r[3]; $y++) {
    for ($x = $r[0]; $x -lt $r[2]; $x++) {
      $bmp.SetPixel($x, $y, $clear)
    }
  }
}

foreach ($season in @('cap', 'beanie')) {
  $src = Join-Path $branding "zetti-$season.png"
  $img = [System.Drawing.Bitmap]::FromFile($src)
  $body = New-TransparentBitmap $img.Width $img.Height
  Copy-Rect $img $body @(0, 0, $img.Width, $img.Height)
  Clear-Rect $body $leftHand
  Clear-Rect $body $rightHand
  $out = Join-Path $branding "zetti-$season-body.png"
  $body.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $body.Dispose()
  $img.Dispose()
  Write-Host "body: $out"
}

$cap = [System.Drawing.Bitmap]::FromFile((Join-Path $branding 'zetti-cap.png'))
foreach ($spec in @(@('zetti-hand-left.png', $leftSprite), @('zetti-hand-right.png', $rightSprite))) {
  $layer = New-TransparentBitmap $cap.Width $cap.Height
  Copy-Rect $cap $layer $spec[1]
  $out = Join-Path $branding $spec[0]
  $layer.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $layer.Dispose()
  Write-Host "hand: $out"
}
$cap.Dispose()
