# Prepare (and optionally publish) the GitHub Pages site from website/.
#
# Default (dry): copies website/ to a temp dir, inits a git repo there on an
# orphan gh-pages branch and commits — nothing leaves this machine.
# With -Push and -RemoteUrl it force-pushes that branch (the only step that
# touches the remote; run it only when you mean it).
#
# Usage:
#   .\tool\publish_site.ps1
#   .\tool\publish_site.ps1 -RemoteUrl https://github.com/OWNER/zentro.git -Push

param(
    [string]$RemoteUrl,
    [switch]$Push
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$site = Join-Path $root 'website'
if (-not (Test-Path (Join-Path $site 'index.html'))) {
    throw "website/index.html not found at $site"
}

$tmp = Join-Path $env:TEMP 'zentro-site-publish'
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
New-Item -ItemType Directory -Path $tmp | Out-Null
Copy-Item -Path (Join-Path $site '*') -Destination $tmp -Recurse -Force
# Hidden files/dirs (e.g. .well-known) are not matched by '*' — copy them too.
Get-ChildItem -Force $site | Where-Object { $_.Name -like '.*' -and $_.Name -notin '.','..' } | ForEach-Object {
    Copy-Item -Path $_.FullName -Destination $tmp -Recurse -Force
}

Push-Location $tmp
try {
    git init -b gh-pages | Out-Null
    git add -A
    git -c user.name='Zentro Site' -c user.email='site@zentro.local' commit -m 'Zentro website (GitHub Pages)' | Out-Null
    Write-Host "Prepared gh-pages branch in $tmp"
    if ($Push) {
        if (-not $RemoteUrl) { throw '-Push requires -RemoteUrl' }
        git remote add origin $RemoteUrl
        git push --force origin gh-pages
        Write-Host "Pushed gh-pages to $RemoteUrl"
    } else {
        Write-Host 'Dry run only. To publish:'
        Write-Host "  git -C `"$tmp`" remote add origin <repo-url>"
        Write-Host "  git -C `"$tmp`" push --force origin gh-pages"
        Write-Host 'Then enable Settings > Pages > Deploy from branch > gh-pages (root).'
    }
}
finally {
    Pop-Location
}
