param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [Parameter(Mandatory = $true)]
    [string]$ReleaseName,

    [Parameter(Mandatory = $true)]
    [string]$BaseRef,

    [string]$TargetRef = 'HEAD',

    [string[]]$Modules,

    [string]$Root
)

$ErrorActionPreference = 'Stop'

$scriptRoot = if ($PSScriptRoot) {
    $PSScriptRoot
}
else {
    Split-Path -Parent $MyInvocation.MyCommand.Path
}

if (-not $Root) {
    $Root = (Resolve-Path (Join-Path $scriptRoot '..')).Path
}

function Invoke-Git {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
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
    $standardOutput = $process.StandardOutput.ReadToEnd()
    $standardError = $process.StandardError.ReadToEnd()
    $process.WaitForExit()

    if ($process.ExitCode -ne 0) {
        $gitMessage = if ($standardError.Trim()) { $standardError.Trim() } else { if ($standardOutput.Trim()) { $standardOutput.Trim() } else { 'No output available' } }
        throw "git $($ArgumentList -join ' ') failed with exit code $($process.ExitCode). $gitMessage"
    }

    return $standardOutput
}

function Copy-RepoFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepoRoot,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationRoot
    )

    $source = Join-Path $RepoRoot $RelativePath
    if (-not (Test-Path $source)) {
        return
    }

    $destination = Join-Path $DestinationRoot $RelativePath
    New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
    Copy-Item -Path $source -Destination $destination -Force
}

$configPath = Join-Path $Root 'config\customers.json'
if (-not (Test-Path $configPath)) {
    throw "Missing config file: $configPath"
}

$config = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

if (-not $Modules -or $Modules.Count -eq 0) {
    $Modules = @($entry.modules)
}

$releaseRoot = Join-Path $Root "customers\$($entry.code)\release\$ReleaseName"
New-Item -ItemType Directory -Force -Path $releaseRoot | Out-Null

$manifest = [ordered]@{
    customer = $entry.code
    releaseName = $ReleaseName
    createdAt = (Get-Date).ToString('o')
    baseRef = $BaseRef
    targetRef = $TargetRef
    modules = @()
}

foreach ($module in $Modules) {
    $repoRoot = Join-Path $Root "customers\$($entry.code)\repo\$module"
    if (-not (Test-Path -PathType Container $repoRoot)) {
        throw "Module repository not found: $repoRoot"
    }

    if (-not (Test-Path -PathType Container (Join-Path $repoRoot '.git'))) {
        throw "Module is not a Git repository: $repoRoot"
    }

    $null = Invoke-Git -ArgumentList @('-C', $repoRoot, 'rev-parse', '--verify', $BaseRef)
    $null = Invoke-Git -ArgumentList @('-C', $repoRoot, 'rev-parse', '--verify', $TargetRef)

    $moduleReleaseRoot = Join-Path $releaseRoot "modules\$module"
    $filesRoot = Join-Path $moduleReleaseRoot 'files'
    New-Item -ItemType Directory -Force -Path $filesRoot | Out-Null

    $changed = New-Object System.Collections.Generic.List[string]
    $deleted = New-Object System.Collections.Generic.List[string]

    $diffOutput = Invoke-Git -ArgumentList @('-C', $repoRoot, 'diff', '--name-status', '-M', $BaseRef, $TargetRef)
    foreach ($line in ($diffOutput -split "`r?`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }

        $parts = $line -split "`t"
        $status = $parts[0]

        if ($status -eq 'D') {
            $deleted.Add($parts[1])
            continue
        }

        if ($status.StartsWith('R')) {
            if ($parts.Length -ge 3) {
                $deleted.Add($parts[1])
                $changed.Add($parts[2])
                Copy-RepoFile -RepoRoot $repoRoot -RelativePath $parts[2] -DestinationRoot $filesRoot
            }
            continue
        }

        if ($parts.Length -ge 2) {
            $relativePath = $parts[1]
            $changed.Add($relativePath)
            Copy-RepoFile -RepoRoot $repoRoot -RelativePath $relativePath -DestinationRoot $filesRoot
        }
    }

    $changed | Set-Content -Path (Join-Path $moduleReleaseRoot 'changed-files.txt') -Encoding UTF8
    $deleted | Set-Content -Path (Join-Path $moduleReleaseRoot 'deleted-files.txt') -Encoding UTF8

    $manifest.modules += [ordered]@{
        name = $module
        changedCount = $changed.Count
        deletedCount = $deleted.Count
        changedFiles = @($changed)
        deletedFiles = @($deleted)
    }
}

$manifestPath = Join-Path $releaseRoot 'manifest.json'
$manifest | ConvertTo-Json -Depth 20 | Set-Content -Path $manifestPath -Encoding UTF8

$releaseNotes = @"
# $ReleaseName

- Customer: $($entry.displayName)
- Base ref: $BaseRef
- Target ref: $TargetRef
- Created at: $($manifest.createdAt)
"@
Set-Content -Path (Join-Path $releaseRoot 'release-notes.md') -Value $releaseNotes -Encoding UTF8

Write-Host "Release package created: $releaseRoot"
