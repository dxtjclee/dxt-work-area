param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$scriptsRoot = Join-Path $Root 'scripts'

foreach ($entry in $config.customers) {
    $launcherPath = Join-Path $scriptsRoot $entry.launcher
    $content = @"
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Open-CustomerWorkspace.ps1" -Customer "$($entry.code)"
"@
    Set-Content -Path $launcherPath -Value $content -Encoding ASCII
}

Write-Host "Customer launchers written to $scriptsRoot"
