param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

foreach ($module in $entry.modules) {
    $moduleRoot = Join-Path $Root "customers\$($entry.code)\repo\$module"
    Write-Host ""
    Write-Host "[$($entry.code)/$module] $moduleRoot"

    if (-not (Test-Path (Join-Path $moduleRoot '.git'))) {
        Write-Host "Not a Git repository"
        continue
    }

    git -C $moduleRoot status --short --branch
}
