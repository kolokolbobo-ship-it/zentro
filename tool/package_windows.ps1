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
    # The app version lives in pubspec.yaml ("version: 1.3.0+4").
    $line = Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*([\d.]+)' | Select-Object -First 1
    if (-not $line) { throw 'No version found in pubspec.yaml.' }
    $Version = $line.Matches[0].Groups[1].Value
}
$release = Join-Path $root 'build\windows\x64\runner\Release'
$exe = Join-Path $release 'zentro.exe'
if (-not (Test-Path $exe)) {
    throw "Release runner not found at $exe. Run .\tool\build.ps1 windows first."
}

# Windows does not come with the Visual C++ runtime. Without these files beside
# it, Zentro would not start on a computer that has never had it installed.
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$runtime = & $vswhere -latest -products * -find 'VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT' | Sort-Object | Select-Object -Last 1
if (-not $runtime) { throw 'The Visual C++ redistributable files were not found in Visual Studio.' }
foreach ($name in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
    Copy-Item (Join-Path $runtime $name) $release -Force
}

$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Path $dist -Force | Out-Null
$zip = Join-Path $dist "Zentro-$Version-windows-portable.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
# Left by an older Flutter: names folders of the computer that built it.
Remove-Item (Join-Path $release 'native_assets.json') -ErrorAction SilentlyContinue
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
