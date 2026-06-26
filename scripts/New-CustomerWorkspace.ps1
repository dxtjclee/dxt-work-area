param(
    [Parameter(Mandatory)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path (& { if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path } }) '..')).Path,

    [switch]$InitializeGit
)

$ErrorActionPreference = 'Stop'

function Write-Template {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TemplatePath,

        [Parameter(Mandatory)]
        [string]$TargetPath,

        [Parameter(Mandatory)]
        [hashtable]$Tokens
    )

    $templateText = Get-Content -Path $TemplatePath -Raw -Encoding UTF8
    foreach ($entry in $Tokens.GetEnumerator()) {
        $token = "{{{0}}}" -f $entry.Key
        $templateText = $templateText.Replace($token, [string]$entry.Value)
    }

    $targetDir = Split-Path -Path $TargetPath -Parent
    if (-not (Test-Path $targetDir)) {
        New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    }

    Set-Content -Path $TargetPath -Value $templateText -Encoding UTF8 -NoNewline
}

$configPath = Join-Path $Root 'config/customers.json'
if (-not (Test-Path $configPath)) {
    throw "Missing config file: $configPath"
}

$configRaw = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$customerEntry = $configRaw.customers | Where-Object { $_.code -eq $Customer }
if (-not $customerEntry) {
    throw "Unknown customer: $Customer"
}

$customerRoot = Join-Path (Join-Path $Root 'customers') $Customer
$readmeTemplate = Join-Path $Root 'templates/customer/README.md'
$gitignoreTemplate = Join-Path $Root 'templates/customer/.gitignore'
$moduleTemplate = Join-Path $Root 'templates/module/README.md'

$requiredDirs = @(
    (Join-Path $customerRoot 'baseline'),
    (Join-Path $customerRoot 'baseline/current'),
    (Join-Path $customerRoot 'release'),
    (Join-Path $customerRoot 'refs'),
    (Join-Path $customerRoot 'docs/notes'),
    (Join-Path $customerRoot 'docs/architecture'),
    (Join-Path $customerRoot 'docs/release-history'),
    (Join-Path $customerRoot 'docs/agentmemory'),
    (Join-Path $customerRoot 'docs/understand'),
    (Join-Path $customerRoot 'docs/local-private')
)

foreach ($dir in $requiredDirs) {
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

$moduleNames = [string[]]$customerEntry.modules
$moduleList = ($moduleNames | ForEach-Object { "- $_" }) -join [Environment]::NewLine

Write-Template `
    -TemplatePath $readmeTemplate `
    -TargetPath (Join-Path $customerRoot 'README.md') `
    -Tokens @{
        CUSTOMER_CODE = $customer
        CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
        MODULE_LIST = $moduleList
    }

Copy-Item -Path $gitignoreTemplate -Destination (Join-Path $customerRoot '.gitignore') -Force

foreach ($module in $moduleNames) {
    $modulePath = Join-Path (Join-Path $customerRoot 'repo') $module
    if (-not (Test-Path $modulePath)) {
        New-Item -ItemType Directory -Path $modulePath -Force | Out-Null
    }

    Write-Template `
        -TemplatePath $moduleTemplate `
        -TargetPath (Join-Path $modulePath 'README.md') `
        -Tokens @{
            CUSTOMER_CODE = $customer
            CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
            MODULE_NAME = $module
        }

    if ($InitializeGit.IsPresent) {
        $gitDir = Join-Path $modulePath '.git'
        if (-not (Test-Path $gitDir)) {
            Push-Location -Path $modulePath
            try {
                git init
                git branch -M main
                git add README.md
                git commit -m ("docs: initialize $customer $module workspace")
            }
            finally {
                Pop-Location
            }
        }
    }
}

Write-Output ("Customer workspace ready: {0}" -f $customerRoot)
