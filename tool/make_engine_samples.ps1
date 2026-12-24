# Makes the short videos for test/engine_limits_test.dart. Needs ffmpeg in PATH
# or in -Ffmpeg; nothing is downloaded.
param([string]$Ffmpeg = 'ffmpeg', [string]$OpenSsl = 'C:\Program Files\Git\usr\bin\openssl.exe')
$ErrorActionPreference = 'Stop'
$out = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\engine_samples'
New-Item -ItemType Directory -Force $out, "$out\hls", "$out\dash" | Out-Null

function New-Sample([string]$Name, [string[]]$Codecs) {
  # Where the parts of DASH go, ffmpeg reads from forward slashes only.
  & $Ffmpeg -v error -y -f lavfi -i 'testsrc=size=320x180:rate=25:duration=3' -f lavfi -i 'sine=duration=3' -pix_fmt yuv420p @Codecs "$out/$Name".Replace("\", "/")
  if ($LASTEXITCODE -ne 0) { throw "ffmpeg could not make $Name" }
}

New-Sample 'h264.mp4' @('-c:v', 'libx264', '-c:a', 'aac')
New-Sample 'vp9.webm' @('-c:v', 'libvpx-vp9', '-c:a', 'libopus')
New-Sample 'av1.webm' @('-c:v', 'libaom-av1', '-cpu-used', '8', '-c:a', 'libopus')
New-Sample 'av1.mp4' @('-c:v', 'libaom-av1', '-cpu-used', '8', '-c:a', 'aac')
New-Sample 'hls\live.m3u8' @('-c:v', 'libx264', '-c:a', 'aac', '-f', 'hls', '-hls_time', '1', '-hls_list_size', '0')
New-Sample 'dash\live.mpd' @('-c:v', 'libx264', '-c:a', 'aac', '-f', 'dash')
# What no video site serves.
New-Sample 'mjpeg.avi' @('-c:v', 'mjpeg', '-pix_fmt', 'yuvj420p', '-c:a', 'pcm_s16le')
New-Sample 'flv1.flv' @('-c:v', 'flv', '-c:a', 'libmp3lame', '-ar', '44100')
New-Sample 'mpeg4.mp4' @('-c:v', 'mpeg4', '-c:a', 'aac')
# A certificate that nobody vouches for.
$ErrorActionPreference = 'Continue'
& $OpenSsl req -x509 -newkey rsa:2048 -nodes -keyout "$out\false.key" -out "$out\false.pem" -days 3650 -subj '/CN=false.example' 2>$null
if ($LASTEXITCODE -ne 0) { throw 'openssl could not make the certificate' }
Write-Output "Samples: $out"
