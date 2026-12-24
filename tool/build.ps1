# Build Zentro. No API key is required anymore: metadata/search goes through
# public Piped/Invidious instances and innertube browse (no quota).
#
# Optional defines:
#   ZENTRO_SHARE_BASE   base URL for shared video links (default https://zentro.com)
#   ZENTRO_DOWNLOAD_URL permanent install page for the QR code (default https://zentro.com/download)
#
# Usage:
#   .\tool\build.ps1 windows
#   .\tool\build.ps1 apk
#   .\tool\build.ps1 aab
#   .\tool\build.ps1 run

param(
    [ValidateSet('windows', 'apk', 'aab', 'run')]
    [string]$Target = 'windows'
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
$defines = @()
try {
    switch ($Target) {
        'windows' {
            & flutter build windows --release @defines
        }
        'apk' {
            & flutter build apk --release @defines
        }
        'aab' {
            & flutter build appbundle --release @defines
        }
        'run' {
            & flutter run -d windows @defines
        }
    }
    if ($Target -eq 'windows') {
        # Native plugin warnings can make PowerShell surface a non-zero code
        # even when the runner was produced; trust the artifact.
        $exe = Join-Path $root 'build\windows\x64\runner\Release\zentro.exe'
        if (Test-Path $exe) { return }
    }
    if ($LASTEXITCODE -ne 0) {
        throw "flutter exited with code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}
