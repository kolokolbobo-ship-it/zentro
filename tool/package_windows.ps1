# Package the Windows release runner as a portable ZIP and, when Inno Setup 6
# is installed, as a per-user installer.
#
# Usage:
#   .\tool\build.ps1 windows
#   .\tool\package_windows.ps1

param(
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Version) {
    # The app version lives in pubspec.yaml ("version: 1.2.0+3").
    $line = Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*([\d.]+)' | Select-Object -First 1
    if (-not $line) { throw 'No version found in pubspec.yaml.' }
    $Version = $line.Matches[0].Groups[1].Value
}
$release = Join-Path $root 'build\windows\x64\runner\Release'
$exe = Join-Path $release 'zentro.exe'
if (-not (Test-Path $exe)) {
    throw "Release runner not found at $exe. Run .\tool\build.ps1 windows first."
}

$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Path $dist -Force | Out-Null
$zip = Join-Path $dist "Zentro-$Version-windows-portable.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $release '*') -DestinationPath $zip -Force
Write-Host "Portable archive: $zip"

$iscc = @(
    'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
    'C:\Program Files\Inno Setup 6\ISCC.exe',
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
    'C:\Program Files\Inno Setup 7\ISCC.exe'
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if ($iscc) {
    & $iscc "/DMyAppVersion=$Version" (Join-Path $root 'installer\zentro.iss')
    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup exited with code $LASTEXITCODE"
    }
    Write-Host "Installer: $(Join-Path $dist "Zentro-$Version-windows-setup.exe")"
}
else {
    Write-Warning 'Inno Setup 6 was not found. The portable ZIP was created; install Inno Setup to build the installer.'
}
