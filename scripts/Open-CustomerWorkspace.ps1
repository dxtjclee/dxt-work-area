param(
    [Parameter(Mandatory)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path (& { if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path } }) '..')).Path
)

$ErrorActionPreference = 'Stop'

function Assert-SafeCustomerCode {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Code
    )

    if ([string]::IsNullOrWhiteSpace($Code) -or [System.IO.Path]::IsPathRooted($Code) -or $Code -match '[\\/]' -or $Code -match '\.\.' -or $Code -notmatch '^[A-Za-z0-9._-]+$') {
        throw "Customer code must be a safe path segment: $Code"
    }
}

$configPath = Join-Path $Root 'config\customers.json'
$config = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

Assert-SafeCustomerCode -Code $entry.code

$customerRoot = Join-Path $Root "customers\$($entry.code)"
if (-not (Test-Path $customerRoot)) {
    throw "Customer workspace not found: $customerRoot"
}

$codeCommand = Get-Command code.cmd -ErrorAction SilentlyContinue
if (-not $codeCommand) {
    $codeCommand = Get-Command code -ErrorAction SilentlyContinue
}

if (-not $codeCommand) {
    throw "VSCode command 'code.cmd' or 'code' was not found in PATH."
}

& $codeCommand.Source $customerRoot
if ($LASTEXITCODE -ne 0) {
    throw "VSCode command failed with exit code $LASTEXITCODE."
}
