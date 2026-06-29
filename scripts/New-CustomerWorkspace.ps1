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
        $token = '{{' + $entry.Key + '}}'
        $templateText = $templateText.Replace($token, [string]$entry.Value)
    }

    $targetDir = Split-Path -Path $TargetPath -Parent
    if (-not (Test-Path $targetDir)) {
        New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    }

    Set-Content -Path $TargetPath -Value $templateText -Encoding UTF8 -NoNewline
}

function Invoke-Git {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$ArgumentList
    )

    $quotedArgs = foreach ($argument in $ArgumentList) {
        if ($argument -match '[\s"]') {
            '"' + ($argument -replace '"', '\"') + '"'
        }
        else {
            $argument
        }
    }

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = 'git'
    $startInfo.Arguments = $quotedArgs -join ' '
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true

    $process = [System.Diagnostics.Process]::Start($startInfo)
    $output = $process.StandardOutput.ReadToEnd()
    $errorOutput = $process.StandardError.ReadToEnd()
    $process.WaitForExit()

    if ($process.ExitCode -ne 0) {
        $message = if ($errorOutput.Trim()) { $errorOutput.Trim() } else { if ($output.Trim()) { $output.Trim() } else { 'No output available' } }
        throw "git $($ArgumentList -join ' ') failed with exit code $($process.ExitCode). $message"
    }

    return $output
}

function Assert-SafeName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Value,

        [Parameter(Mandatory)]
        [string]$FieldName
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw "$FieldName is required."
    }

    if ([System.IO.Path]::IsPathRooted($Value) -or $Value -match '[\\/]' -or $Value -match '\.\.') {
        throw "$FieldName must be a safe path segment: $Value"
    }

    if ($Value -notmatch '^[A-Za-z0-9._-]+$') {
        throw "$FieldName contains unsupported characters: $Value"
    }
}

$configPath = Join-Path $Root 'config/customers.json'
if (-not (Test-Path $configPath)) {
    throw "Missing config file: $configPath"
}

$configRaw = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$customerEntry = $configRaw.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $customerEntry) {
    throw "Unknown customer: $Customer"
}

Assert-SafeName -Value $customerEntry.code -FieldName 'Customer code'
$moduleNames = [string[]]$customerEntry.modules
foreach ($module in $moduleNames) {
    Assert-SafeName -Value $module -FieldName 'Module name'
}

$customerRoot = Join-Path (Join-Path $Root 'customers') $customerEntry.code
$readmeTemplate = Join-Path $Root 'templates/customer/README.md'
$agentsTemplate = Join-Path $Root 'templates/customer/AGENTS.md'
$gitignoreTemplate = Join-Path $Root 'templates/customer/.gitignore'
$moduleTemplate = Join-Path $Root 'templates/module/README.md'
$moduleGitignoreTemplate = Join-Path $Root 'templates/module/.gitignore'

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

$moduleList = ($moduleNames | ForEach-Object { "- $_" }) -join [Environment]::NewLine

$customerReadmePath = Join-Path $customerRoot 'README.md'
if (-not (Test-Path $customerReadmePath)) {
    Write-Template `
        -TemplatePath $readmeTemplate `
        -TargetPath $customerReadmePath `
        -Tokens @{
            CUSTOMER_CODE = $customerEntry.code
            CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
            MODULE_LIST = $moduleList
        }
}

$customerAgentsPath = Join-Path $customerRoot 'AGENTS.md'
if (-not (Test-Path $customerAgentsPath)) {
    Write-Template `
        -TemplatePath $agentsTemplate `
        -TargetPath $customerAgentsPath `
        -Tokens @{
            CUSTOMER_CODE = $customerEntry.code
            CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
            MODULE_LIST = $moduleList
        }
}

$customerGitignorePath = Join-Path $customerRoot '.gitignore'
if (-not (Test-Path $customerGitignorePath)) {
    Copy-Item -Path $gitignoreTemplate -Destination $customerGitignorePath
}

foreach ($module in $moduleNames) {
    $modulePath = Join-Path (Join-Path $customerRoot 'repo') $module
    if (-not (Test-Path $modulePath)) {
        New-Item -ItemType Directory -Path $modulePath -Force | Out-Null
    }

    $moduleReadmePath = Join-Path $modulePath 'README.md'
    if (-not (Test-Path $moduleReadmePath)) {
        Write-Template `
            -TemplatePath $moduleTemplate `
            -TargetPath $moduleReadmePath `
            -Tokens @{
                CUSTOMER_CODE = $customerEntry.code
                CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
                MODULE_NAME = $module
            }
    }

    $moduleGitignorePath = Join-Path $modulePath '.gitignore'
    if (-not (Test-Path $moduleGitignorePath)) {
        Copy-Item -Path $moduleGitignoreTemplate -Destination $moduleGitignorePath
    }

    if ($InitializeGit.IsPresent) {
        $gitDir = Join-Path $modulePath '.git'
        if (-not (Test-Path $gitDir)) {
            Invoke-Git -ArgumentList @('-C', $modulePath, 'init')
            Invoke-Git -ArgumentList @('-C', $modulePath, 'branch', '-M', 'main')
            Invoke-Git -ArgumentList @('-C', $modulePath, 'add', 'README.md', '.gitignore')
            Invoke-Git -ArgumentList @('-C', $modulePath, 'commit', '-m', "docs: initialize $($customerEntry.code) $module workspace")
        }
    }
}

Write-Output ("Customer workspace ready: {0}" -f $customerRoot)
