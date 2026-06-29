param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [Parameter(Mandatory = $true)]
    [string]$ReleaseName,

    [Parameter(Mandatory = $true)]
    [string]$BaseRef,

    [string]$TargetRef = 'HEAD',

    [string[]]$Modules,

    [string]$TaskId,

    [string]$RequestedBy,

    [ValidateSet('L0', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')]
    [string]$PolicyLevel = 'L3',

    [ValidateSet('pending', 'passed', 'failed', 'not_applicable')]
    [string]$ValidationStatus = 'pending',

    [string]$ApprovedBy,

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

function Assert-PathSegmentNameSafe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value,

        [Parameter(Mandatory = $true)]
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

function Test-GitWorkTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepoRoot
    )

    try {
        $result = (Invoke-Git -ArgumentList @('-C', $RepoRoot, 'rev-parse', '--is-inside-work-tree')).Trim()
        return ($result -eq 'true')
    }
    catch {
        return $false
    }
}

function Resolve-GitCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepoRoot,

        [Parameter(Mandatory = $true)]
        [string]$Ref
    )

    return (Invoke-Git -ArgumentList @('-C', $RepoRoot, 'rev-parse', '--verify', "$Ref^{commit}")).Trim()
}

function Remove-SafeDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedParent
    )

    if (-not (Test-Path $Path)) {
        return
    }

    $parentFull = [System.IO.Path]::GetFullPath($ExpectedParent).TrimEnd('\', '/')
    $pathFull = [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
    $separator = [System.IO.Path]::DirectorySeparatorChar

    if ($pathFull -eq $parentFull -or -not $pathFull.StartsWith("$parentFull$separator", [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove directory outside expected parent. Parent=$parentFull, Path=$pathFull"
    }

    Remove-Item -LiteralPath $pathFull -Recurse -Force
}

function Remove-GitWorktree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepoRoot,

        [Parameter(Mandatory = $true)]
        [string]$WorktreePath
    )

    if (-not (Test-Path $WorktreePath)) {
        return
    }

    try {
        $null = Invoke-Git -ArgumentList @('-C', $RepoRoot, 'worktree', 'remove', '--force', $WorktreePath)
    }
    catch {
        Remove-SafeDirectory -Path $WorktreePath -ExpectedParent ([System.IO.Path]::GetTempPath())
    }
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

function Write-TokenizedFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TemplatePath,

        [Parameter(Mandatory = $true)]
        [string]$TargetPath,

        [Parameter(Mandatory = $true)]
        [hashtable]$Tokens
    )

    $content = Get-Content -Path $TemplatePath -Raw -Encoding UTF8
    foreach ($entry in $Tokens.GetEnumerator()) {
        $token = '{{' + $entry.Key + '}}'
        $content = $content.Replace($token, [string]$entry.Value)
    }

    Set-Content -Path $TargetPath -Value $content -Encoding UTF8 -NoNewline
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

Assert-PathSegmentNameSafe -Value $entry.code -FieldName 'Customer code'
Assert-ReleaseNameSafe -ReleaseName $ReleaseName

if ([string]::IsNullOrWhiteSpace($TaskId)) {
    $TaskId = $ReleaseName
}

if ([string]::IsNullOrWhiteSpace($RequestedBy)) {
    $RequestedBy = if ($env:USERNAME) { $env:USERNAME } else { 'unknown' }
}

if (-not $Modules -or $Modules.Count -eq 0) {
    $Modules = @($entry.modules)
}
$Modules = Assert-ModulesConfigured -Customer $Customer -ConfiguredModules @($entry.modules) -Modules $Modules

$releaseRoot = Join-Path $Root "customers\$($entry.code)\release\$ReleaseName"
if (Test-Path $releaseRoot) {
    throw "Release package already exists: $releaseRoot"
}

$releaseParent = Split-Path -Path $releaseRoot -Parent
if (-not (Test-Path $releaseParent)) {
    New-Item -ItemType Directory -Path $releaseParent -Force | Out-Null
}

$moduleContexts = foreach ($module in $Modules) {
    $repoRoot = Join-Path $Root "customers\$($entry.code)\repo\$module"
    if (-not (Test-Path -PathType Container $repoRoot)) {
        throw "Module repository not found: $repoRoot"
    }

    if (-not (Test-GitWorkTree -RepoRoot $repoRoot)) {
        throw "Module is not a Git repository: $repoRoot"
    }

    $baseCommit = Resolve-GitCommit -RepoRoot $repoRoot -Ref $BaseRef
    $targetCommit = Resolve-GitCommit -RepoRoot $repoRoot -Ref $TargetRef
    $statusOutput = Invoke-Git -ArgumentList @('-C', $repoRoot, 'status', '--porcelain')
    if (-not [string]::IsNullOrWhiteSpace($statusOutput)) {
        throw "Module repository has uncommitted changes. Commit or stash before export: $repoRoot"
    }

    $currentBranch = (Invoke-Git -ArgumentList @('-C', $repoRoot, 'branch', '--show-current')).Trim()

    [pscustomobject]@{
        Name = $module
        RepoRoot = $repoRoot
        BaseCommit = $baseCommit
        TargetCommit = $targetCommit
        CurrentBranch = $currentBranch
    }
}

$stagingRoot = Join-Path $releaseParent (".{0}.staging-{1}" -f $ReleaseName, [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $stagingRoot | Out-Null

$manifest = [ordered]@{
    customer = $entry.code
    releaseName = $ReleaseName
    createdAt = (Get-Date).ToString('o')
    baseRef = $BaseRef
    targetRef = $TargetRef
    evidence = [ordered]@{
        taskId = $TaskId
        requestedBy = $RequestedBy
        policyLevel = $PolicyLevel
        validationStatus = $ValidationStatus
        approvedBy = if ([string]::IsNullOrWhiteSpace($ApprovedBy)) { $null } else { $ApprovedBy }
    }
    modules = @()
}

try {
    foreach ($moduleContext in $moduleContexts) {
        $module = $moduleContext.Name
        $repoRoot = $moduleContext.RepoRoot
        $targetWorktreeRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('dxt-release-target-' + [Guid]::NewGuid().ToString('N'))

        try {
            $null = Invoke-Git -ArgumentList @('-C', $repoRoot, 'worktree', 'add', '--detach', $targetWorktreeRoot, $moduleContext.TargetCommit)

            $moduleReleaseRoot = Join-Path $stagingRoot "modules\$module"
            $filesRoot = Join-Path $moduleReleaseRoot 'files'
            New-Item -ItemType Directory -Force -Path $filesRoot | Out-Null

            $changed = New-Object System.Collections.Generic.List[string]
            $deleted = New-Object System.Collections.Generic.List[string]

            $diffOutput = Invoke-Git -ArgumentList @('-C', $repoRoot, 'diff', '--name-status', '-z', '-M', $moduleContext.BaseCommit, $moduleContext.TargetCommit)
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
                    $null = Validate-GitRelativePath -Path $newPath -Module $module -PathType 'renamed destination' -RootPath $targetWorktreeRoot

                    $deleted.Add($oldPath)
                    $changed.Add($newPath)
                    Copy-RepoFile -RepoRoot $targetWorktreeRoot -RelativePath $newPath -DestinationRoot $filesRoot -Module $module
                    continue
                }

                if ($statusKind -eq 'A' -or $statusKind -eq 'M') {
                    if ($tokenIndex -ge $diffTokens.Length) {
                        throw "Malformed git diff output for module '$module': missing path for status '$status'."
                    }

                    $relativePath = $diffTokens[$tokenIndex]
                    $tokenIndex++
                    $null = Validate-GitRelativePath -Path $relativePath -Module $module -PathType 'changed' -RootPath $targetWorktreeRoot

                    $changed.Add($relativePath)
                    Copy-RepoFile -RepoRoot $targetWorktreeRoot -RelativePath $relativePath -DestinationRoot $filesRoot -Module $module
                    continue
                }

                throw "Malformed or unsupported git diff status '$status' for module '$module'."
            }

            $changed | Set-Content -Path (Join-Path $moduleReleaseRoot 'changed-files.txt') -Encoding UTF8
            $deleted | Set-Content -Path (Join-Path $moduleReleaseRoot 'deleted-files.txt') -Encoding UTF8

            $manifest.modules += [ordered]@{
                name = $module
                repoPath = $repoRoot
                currentBranch = $moduleContext.CurrentBranch
                baseCommit = $moduleContext.BaseCommit
                targetCommit = $moduleContext.TargetCommit
                changedCount = $changed.Count
                deletedCount = $deleted.Count
                changedFiles = @($changed)
                deletedFiles = @($deleted)
            }
        }
        finally {
            Remove-GitWorktree -RepoRoot $repoRoot -WorktreePath $targetWorktreeRoot
        }
    }

    $manifestPath = Join-Path $stagingRoot 'manifest.json'
    $manifest | ConvertTo-Json -Depth 20 | Set-Content -Path $manifestPath -Encoding UTF8

    $validationTemplatePath = Join-Path $Root 'templates\release\validation-checklist.md'
    if (-not (Test-Path $validationTemplatePath)) {
        throw "Missing release validation template: $validationTemplatePath"
    }

    Write-TokenizedFile `
        -TemplatePath $validationTemplatePath `
        -TargetPath (Join-Path $stagingRoot 'validation-checklist.md') `
        -Tokens @{
            RELEASE_NAME = $ReleaseName
            CUSTOMER_CODE = $entry.code
            CUSTOMER_DISPLAY_NAME = $entry.displayName
            TASK_ID = $TaskId
            BASE_REF = $BaseRef
            TARGET_REF = $TargetRef
            POLICY_LEVEL = $PolicyLevel
        }

    $releaseNotes = @"
# $ReleaseName

- Customer: $($entry.displayName)
- Base ref: $BaseRef
- Target ref: $TargetRef
- Created at: $($manifest.createdAt)
- Task ID: $TaskId
- Requested by: $RequestedBy
- Policy level: $PolicyLevel
- Validation status: $ValidationStatus
"@
    Set-Content -Path (Join-Path $stagingRoot 'release-notes.md') -Value $releaseNotes -Encoding UTF8
    Move-Item -LiteralPath $stagingRoot -Destination $releaseRoot
}
catch {
    Remove-SafeDirectory -Path $stagingRoot -ExpectedParent $releaseParent
    throw
}

Write-Host "Release package created: $releaseRoot"
