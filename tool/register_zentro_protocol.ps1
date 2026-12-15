# Registers the zentro:// protocol for the current Windows user so browsers
# and other apps can open Zentro links (zentro://watch/<videoId>).
#
# Usage:
#   .\tool\register_zentro_protocol.ps1
#   .\tool\register_zentro_protocol.ps1 -ExePath "C:\path\to\zentro.exe"
#
# Remove with: .\tool\register_zentro_protocol.ps1 -Unregister

param(
    [string]$ExePath,
    [switch]$Unregister
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $ExePath) {
    $ExePath = Join-Path $root 'build\windows\x64\runner\Release\zentro.exe'
}
if (-not (Test-Path $ExePath)) {
    throw "Zentro executable not found at '$ExePath'. Build first or pass -ExePath."
}

$key = 'HKCU:\Software\Classes\zentro'
if ($Unregister) {
    if (Test-Path $key) { Remove-Item $key -Recurse -Force }
    Write-Host 'zentro:// protocol unregistered.'
    return
}

New-Item -Path $key -Force | Out-Null
Set-ItemProperty -Path $key -Name '(Default)' -Value 'URL:Zentro Protocol'
Set-ItemProperty -Path $key -Name 'URL Protocol' -Value ''
$commandKey = Join-Path $key 'shell\open\command'
New-Item -Path $commandKey -Force | Out-Null
Set-ItemProperty -Path $commandKey -Name '(Default)' -Value "`"$ExePath`" `"%1`""
Write-Host "zentro:// protocol registered for $ExePath"
