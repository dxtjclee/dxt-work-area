param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [string]$Root
)

$ErrorActionPreference = 'Stop'

$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $Root) {
    $Root = (Resolve-Path (Join-Path $scriptRoot '..')).Path
}

function Assert-SafeName {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value,

        [Parameter(Mandatory = $true)]
        [string]$FieldName
    )

    if ([string]::IsNullOrWhiteSpace($Value) -or [System.IO.Path]::IsPathRooted($Value) -or $Value -match '[\\/]' -or $Value -match '\.\.' -or $Value -notmatch '^[A-Za-z0-9._-]+$') {
        throw "$FieldName must be a safe path segment: $Value"
    }
}

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

Assert-SafeName -Value $entry.code -FieldName 'Customer code'
foreach ($module in $entry.modules) {
    Assert-SafeName -Value $module -FieldName 'Module name'
}

foreach ($module in $entry.modules) {
    $moduleRoot = Join-Path $Root "customers\$($entry.code)\repo\$module"
    $moduleTag = "[$($entry.code)/$module]"
    Write-Host ""
    Write-Host "$moduleTag $moduleRoot"

    if (-not (Test-Path $moduleRoot -PathType Container)) {
        Write-Host "Missing module folder"
        continue
    }

    if (-not (Test-Path (Join-Path $moduleRoot '.git'))) {
        Write-Host "Not a Git repository"
        continue
    }

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = 'git'
    $startInfo.Arguments = "-C `"$moduleRoot`" status --short --branch"
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true

    $process = [System.Diagnostics.Process]::Start($startInfo)
    $standardOutput = $process.StandardOutput.ReadToEnd()
    $standardError = $process.StandardError.ReadToEnd()
    $process.WaitForExit()

    if ($process.ExitCode -ne 0) {
        $gitMessage = if ($standardError.Trim()) { $standardError.Trim() } elseif ($standardOutput.Trim()) { $standardOutput.Trim() } else { 'No output available' }
        Write-Host "Git status failed for $moduleTag $($moduleRoot): $gitMessage"
        continue
    }

    if ($standardOutput) {
        $standardOutput = $standardOutput.TrimEnd([Environment]::NewLine)
        if ($standardOutput) {
            $standardOutput -split "`r?`n" | ForEach-Object { Write-Host $_ }
        }
    }
}
