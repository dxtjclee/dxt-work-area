param(
    [Parameter(Mandatory)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$configPath = Join-Path $Root 'config\customers.json'
$config = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

$customerRoot = Join-Path $Root "customers\$($entry.code)"
if (-not (Test-Path $customerRoot)) {
    throw "Customer workspace not found: $customerRoot"
}

$codeCommand = Get-Command code -ErrorAction SilentlyContinue
if (-not $codeCommand) {
    throw "VSCode command 'code' was not found in PATH."
}

code $customerRoot
