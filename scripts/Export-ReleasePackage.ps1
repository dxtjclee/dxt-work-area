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

$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $Root) {
    $Root = (Resolve-Path (Join-Path $scriptRoot '..')).Path
}

function Assert-ReleaseNameSafe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ReleaseName
    )

    if ([string]::IsNullOrWhiteSpace($ReleaseName)) {
        throw 'ReleaseName is required.'
    }

    if ([System.IO.Path]::IsPathRooted($ReleaseName)) {
        throw "ReleaseName must not be rooted: $ReleaseName"
    }

    if ($ReleaseName -notmatch '^[A-Za-z0-9._-]+$') {
        throw "ReleaseName contains unsupported characters: $ReleaseName"
    }

    if ($ReleaseName -match '\.\.') {
        throw "ReleaseName contains path traversal segments: $ReleaseName"
    }
}

function Assert-ModulesConfigured {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Customer,

        [Parameter(Mandatory = $true)]
        [string[]]$ConfiguredModules,

        [Parameter(Mandatory = $true)]
        [string[]]$Modules
    )

    $validatedModules = New-Object System.Collections.Generic.List[string]

    foreach ($module in $Modules) {
        if ([string]::IsNullOrWhiteSpace($module)) {
            throw "Module name is required."
        }

        if ($module -match '[\\/]' -or $module -match '(?<=^|[\\/])\.\.(?=[\\/]|$)') {
            throw "Module name appears to contain an unsafe path: $module"
        }

        if (-not ($module -match '^[A-Za-z0-9._-]+$')) {
            throw "Module name contains unsupported characters: $module"
        }

        if (-not ($ConfiguredModules -contains $module)) {
            throw "Module '$module' is not configured for customer '$Customer'."
        }

        $validatedModules.Add($module)
    }

    return $validatedModules
}

function Resolve-SafeChildPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RootPath,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath,

        [Parameter(Mandatory = $true)]
        [string]$Context,

        [string]$Module
    )

    if ([string]::IsNullOrWhiteSpace($RelativePath)) {
        throw "Unsafe ${Context}: empty relative path in module '$Module'."
    }

    if ([System.IO.Path]::IsPathRooted($RelativePath)) {
        throw "Unsafe ${Context}: rooted path for module '$Module': $RelativePath"
    }

    if ($RelativePath -match '(?<=^|[\\/])\.\.(?=[\\/]|$)') {
        throw "Unsafe ${Context}: path traversal segment in module '$Module': $RelativePath"
    }

    if ($RelativePath.IndexOfAny(@([char]0x09, [char]0x0A, [char]0x0D)) -ge 0) {
        throw "Unsafe ${Context}: control characters in path for module '$Module': $RelativePath"
    }

    $rootFull = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\', '/')
    $resolved = [System.IO.Path]::GetFullPath((Join-Path $RootPath $RelativePath))
    $separator = [System.IO.Path]::DirectorySeparatorChar

    if ($resolved -ne $rootFull -and -not $resolved.StartsWith("$rootFull$separator", [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Unsafe ${Context}: resolved path escapes expected root for module '$Module'. Root=$rootFull, Resolved=$resolved"
    }

    return $resolved
}

function Validate-GitRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Module,

        [Parameter(Mandatory = $true)]
        [string]$PathType,

        [Parameter(Mandatory = $true)]
        [string]$RootPath
    )

    try {
        return (Resolve-SafeChildPath -RootPath $RootPath -RelativePath $Path -Context $PathType -Module $Module)
    }
    catch {
        throw "[module $Module] Unsafe $PathType path '$Path'. $($_.Exception.Message)"
    }
}

function Invoke-Git {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$ArgumentList
    )

    $quotedArgs = foreach ($argument in $ArgumentList) {
        if ($argument -match '[\s\"]') {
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
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepoRoot,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationRoot,

        [Parameter(Mandatory = $true)]
        [string]$Module
    )

    $source = Resolve-SafeChildPath -RootPath $RepoRoot -RelativePath $RelativePath -Context 'source path' -Module $Module
    if (-not (Test-Path $source)) {
        throw "Expected source file does not exist for module '$Module': $RelativePath"
    }

    $destination = Resolve-SafeChildPath -RootPath $DestinationRoot -RelativePath $RelativePath -Context 'destination path' -Module $Module
    $destinationParent = Split-Path -Parent $destination
    if (-not [string]::IsNullOrWhiteSpace($destinationParent)) {
        New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
    }

    Copy-Item -LiteralPath $source -Destination $destination -Force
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

Assert-ReleaseNameSafe -ReleaseName $ReleaseName

if (-not $Modules -or $Modules.Count -eq 0) {
    $Modules = @($entry.modules)
}
$Modules = Assert-ModulesConfigured -Customer $Customer -ConfiguredModules @($entry.modules) -Modules $Modules

$releaseRoot = Join-Path $Root "customers\$($entry.code)\release\$ReleaseName"
if (Test-Path $releaseRoot) {
    throw "Release package already exists: $releaseRoot"
}

$moduleContexts = foreach ($module in $Modules) {
    $repoRoot = Join-Path $Root "customers\$($entry.code)\repo\$module"
    if (-not (Test-Path -PathType Container $repoRoot)) {
        throw "Module repository not found: $repoRoot"
    }

    if (-not (Test-Path -PathType Container (Join-Path $repoRoot '.git'))) {
        throw "Module is not a Git repository: $repoRoot"
    }

    $null = Invoke-Git -ArgumentList @('-C', $repoRoot, 'rev-parse', '--verify', $BaseRef)
    $null = Invoke-Git -ArgumentList @('-C', $repoRoot, 'rev-parse', '--verify', $TargetRef)

    [pscustomobject]@{
        Name = $module
        RepoRoot = $repoRoot
    }
}

New-Item -ItemType Directory -Force -Path $releaseRoot | Out-Null

$manifest = [ordered]@{
    customer = $entry.code
    releaseName = $ReleaseName
    createdAt = (Get-Date).ToString('o')
    baseRef = $BaseRef
    targetRef = $TargetRef
    modules = @()
}

foreach ($moduleContext in $moduleContexts) {
    $module = $moduleContext.Name
    $repoRoot = $moduleContext.RepoRoot
    $moduleReleaseRoot = Join-Path $releaseRoot "modules\$module"
    $filesRoot = Join-Path $moduleReleaseRoot 'files'
    New-Item -ItemType Directory -Force -Path $filesRoot | Out-Null

    $changed = New-Object System.Collections.Generic.List[string]
    $deleted = New-Object System.Collections.Generic.List[string]

    $diffOutput = Invoke-Git -ArgumentList @('-C', $repoRoot, 'diff', '--name-status', '-z', '-M', $BaseRef, $TargetRef)
    $diffTokens = $diffOutput -split "`0"
    $tokenIndex = 0

    while ($tokenIndex -lt $diffTokens.Length) {
        $status = $diffTokens[$tokenIndex]
        $tokenIndex++

        if ([string]::IsNullOrWhiteSpace($status)) {
            continue
        }

        if ($status.Length -eq 0) {
            continue
        }

        $statusKind = $status[0]

        if ($statusKind -eq 'D') {
            if ($tokenIndex -ge $diffTokens.Length) {
                throw "Malformed git diff output for module '$module': missing deleted path for status '$status'."
            }

            $relativePath = $diffTokens[$tokenIndex]
            $tokenIndex++
            $null = Validate-GitRelativePath -Path $relativePath -Module $module -PathType 'deleted' -RootPath $repoRoot
            $deleted.Add($relativePath)
            continue
        }

        if ($statusKind -eq 'R') {
            if (($tokenIndex + 1) -ge $diffTokens.Length) {
                throw "Malformed git diff output for module '$module': rename record missing old/new paths for status '$status'."
            }

            $oldPath = $diffTokens[$tokenIndex]
            $newPath = $diffTokens[$tokenIndex + 1]
            $tokenIndex += 2

            $null = Validate-GitRelativePath -Path $oldPath -Module $module -PathType 'deleted (rename source)' -RootPath $repoRoot
            $null = Validate-GitRelativePath -Path $newPath -Module $module -PathType 'renamed destination' -RootPath $repoRoot

            $deleted.Add($oldPath)
            $changed.Add($newPath)
            Copy-RepoFile -RepoRoot $repoRoot -RelativePath $newPath -DestinationRoot $filesRoot -Module $module
            continue
        }

        if ($statusKind -eq 'A' -or $statusKind -eq 'M') {
            if ($tokenIndex -ge $diffTokens.Length) {
                throw "Malformed git diff output for module '$module': missing path for status '$status'."
            }

            $relativePath = $diffTokens[$tokenIndex]
            $tokenIndex++
            $null = Validate-GitRelativePath -Path $relativePath -Module $module -PathType 'changed' -RootPath $repoRoot

            $changed.Add($relativePath)
            Copy-RepoFile -RepoRoot $repoRoot -RelativePath $relativePath -DestinationRoot $filesRoot -Module $module
            continue
        }

        throw "Malformed or unsupported git diff status '$status' for module '$module'."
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
