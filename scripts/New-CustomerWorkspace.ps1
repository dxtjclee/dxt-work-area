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

function Add-ManagedMarkdownSectionIfMissing {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$StartMarker,

        [Parameter(Mandatory)]
        [string]$EndMarker,

        [Parameter(Mandatory)]
        [string]$Section
    )

    if (-not (Test-Path $Path)) {
        return
    }

    $existingText = Get-Content -Path $Path -Raw -Encoding UTF8
    if ($existingText.Contains($StartMarker) -or $existingText.Contains($EndMarker)) {
        return
    }

    $separator = ''
    if ($existingText.Length -gt 0) {
        if ($existingText -match "(\r\n|\n|\r)$") {
            $separator = [Environment]::NewLine
        }
        else {
            $separator = [Environment]::NewLine + [Environment]::NewLine
        }
    }

    $updatedText = $existingText + $separator + $Section.Trim() + [Environment]::NewLine
    Set-Content -Path $Path -Value $updatedText -Encoding UTF8 -NoNewline
}

function Move-LegacyCompletedIssues {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$IssuesPath
    )

    $closedPath = Join-Path $IssuesPath 'closed'
    $reserved = @('_temp', '_template', 'closed', 'canceled')
    [regex]$completedStatusPattern = '(?m)^- Status: Completed\r?$'
    foreach ($issueDirectory in @(Get-ChildItem -LiteralPath $IssuesPath -Directory -Force)) {
        if ($issueDirectory.Name -in $reserved) {
            continue
        }

        $readmePath = Join-Path $issueDirectory.FullName 'README.md'
        if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) {
            continue
        }

        $originalReadme = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
        if (-not $completedStatusPattern.IsMatch($originalReadme)) {
            continue
        }

        $destinationPath = Join-Path $closedPath $issueDirectory.Name
        if (Test-Path -LiteralPath $destinationPath) {
            throw "Legacy issue archive destination already exists: $destinationPath"
        }

        $updatedReadme = $completedStatusPattern.Replace($originalReadme, '- Status: Closed', 1)
        try {
            Set-Content -LiteralPath $readmePath -Value $updatedReadme -Encoding UTF8 -NoNewline
            Move-Item -LiteralPath $issueDirectory.FullName -Destination $destinationPath -ErrorAction Stop
        }
        catch {
            $originalError = $_
            $rollbackErrors = New-Object System.Collections.Generic.List[string]

            if ((Test-Path -LiteralPath $destinationPath -PathType Container) -and -not (Test-Path -LiteralPath $issueDirectory.FullName)) {
                try { Move-Item -LiteralPath $destinationPath -Destination $issueDirectory.FullName -ErrorAction Stop }
                catch { [void]$rollbackErrors.Add("Failed to restore legacy issue directory: $($_.Exception.Message)") }
            }

            foreach ($rollbackRoot in @($issueDirectory.FullName, $destinationPath)) {
                $rollbackReadmePath = Join-Path $rollbackRoot 'README.md'
                if (Test-Path -LiteralPath $rollbackReadmePath -PathType Leaf) {
                    try { Set-Content -LiteralPath $rollbackReadmePath -Value $originalReadme -Encoding UTF8 -NoNewline }
                    catch { [void]$rollbackErrors.Add("Failed to restore legacy issue README: $($_.Exception.Message)") }
                }
            }

            if ($rollbackErrors.Count -gt 0) {
                throw "Legacy issue migration failed and rollback was incomplete. Original error: $($originalError.Exception.Message)$([Environment]::NewLine)$([string]::Join([Environment]::NewLine, $rollbackErrors))"
            }
            throw $originalError
        }
    }
}

function Sync-CodexTaskTemplate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TemplatePath,

        [Parameter(Mandatory)]
        [string]$TargetPath
    )

    if (-not (Test-Path $TargetPath)) {
        Copy-Item -Path $TemplatePath -Destination $TargetPath
        return
    }

    $templateJson = Get-Content -Path $TemplatePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $templateTask = $templateJson.tasks | Where-Object { $_.label -eq 'Start Codex' } | Select-Object -First 1
    if (-not $templateTask) {
        throw "Template tasks.json does not define Start Codex: $TemplatePath"
    }

    try {
        $currentJson = Get-Content -Path $TargetPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        return
    }

    if (-not $currentJson.tasks) {
        return
    }

    $updated = $false
    $tasks = @()
    foreach ($task in @($currentJson.tasks)) {
        if ($task.label -eq 'Start Codex' -and $task.command -eq 'codex') {
            $tasks += $templateTask
            $updated = $true
        }
        else {
            $tasks += $task
        }
    }

    if (-not $updated) {
        return
    }

    $currentJson.tasks = @($tasks)
    $currentJson | ConvertTo-Json -Depth 20 | Set-Content -Path $TargetPath -Encoding UTF8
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

function Get-GitRemoteUrl {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RepoPath,

        [Parameter(Mandatory)]
        [string]$RemoteName
    )

    try {
        return (Invoke-Git -ArgumentList @('-C', $RepoPath, 'remote', 'get-url', $RemoteName)).Trim()
    }
    catch {
        return $null
    }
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
$tasksTemplate = Join-Path $Root 'templates/customer/.vscode/tasks.json'
$issueTemplateRoot = Join-Path $Root 'templates/customer/issues/_template'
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
    (Join-Path $customerRoot 'docs/local-private'),
    (Join-Path $customerRoot 'issues'),
    (Join-Path $customerRoot 'issues/_temp'),
    (Join-Path $customerRoot 'issues/_template'),
    (Join-Path $customerRoot 'issues/closed'),
    (Join-Path $customerRoot 'issues/canceled'),
    (Join-Path $customerRoot '.vscode')
)

foreach ($dir in $requiredDirs) {
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

$issuesPath = Join-Path $customerRoot 'issues'
Move-LegacyCompletedIssues -IssuesPath $issuesPath

$moduleList = ($moduleNames | ForEach-Object { "- $_" }) -join [Environment]::NewLine
$managedIssueIntakeStartMarker = '<!-- DXT: issue-intake:start -->'
$managedIssueIntakeEndMarker = '<!-- DXT: issue-intake:end -->'
$issueIntakePhrase = [string]::Concat([char]0xC774, [char]0xC288, ' ', [char]0xB9CC, [char]0xB4E4, [char]0xC5B4, [char]0xC918)

$managedIssueReadmeSection = @'
<!-- DXT: issue-intake:start -->
## Issue Intake

- Put customer-provided issue files under `issues/_temp`.
- Tell Codex `{{ISSUE_INTAKE_PHRASE}}` when the files are ready to convert into an issue.
- The issue generator creates `issues/yyyy-MM-dd-<slug>/source`, moves the source files there, creates `evidence/` for analysis artifacts, and leaves `issues/_temp` empty.
- Do not use status folders such as `open`, `waiting`, or `closed`; create issue folders directly under `issues`.
<!-- DXT: issue-intake:end -->
'@
$managedIssueReadmeSection = $managedIssueReadmeSection.Replace('{{ISSUE_INTAKE_PHRASE}}', $issueIntakePhrase)

$managedIssueAgentsSection = @'
<!-- DXT: issue-intake:start -->
## Issue Intake

When the user says `{{ISSUE_INTAKE_PHRASE}}`:

- Inspect `issues/_temp` for customer-provided files.
- Summarize and analyze the source files before creating the issue.
- Call the root `scripts/New-CustomerIssue.ps1` with the customer code, summary, and any request, analysis, or worklog text.
- Create a direct issue folder under `issues`, move source files into `source/`, create or use `evidence/`, and leave `issues/_temp` empty.
- Do not use status folders such as `open`, `waiting`, or `closed`.
<!-- DXT: issue-intake:end -->
'@
$managedIssueAgentsSection = $managedIssueAgentsSection.Replace('{{ISSUE_INTAKE_PHRASE}}', $issueIntakePhrase)

$customerReadmePath = Join-Path $customerRoot 'README.md'
if (-not (Test-Path $customerReadmePath)) {
    Write-Template `
        -TemplatePath $readmeTemplate `
        -TargetPath $customerReadmePath `
        -Tokens @{
            CUSTOMER_CODE = $customerEntry.code
            CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
            MODULE_LIST = $moduleList
            ISSUE_INTAKE_PHRASE = $issueIntakePhrase
        }
}
Add-ManagedMarkdownSectionIfMissing `
    -Path $customerReadmePath `
    -StartMarker $managedIssueIntakeStartMarker `
    -EndMarker $managedIssueIntakeEndMarker `
    -Section $managedIssueReadmeSection

$customerAgentsPath = Join-Path $customerRoot 'AGENTS.md'
if (-not (Test-Path $customerAgentsPath)) {
    Write-Template `
        -TemplatePath $agentsTemplate `
        -TargetPath $customerAgentsPath `
        -Tokens @{
            CUSTOMER_CODE = $customerEntry.code
            CUSTOMER_DISPLAY_NAME = $customerEntry.displayName
            MODULE_LIST = $moduleList
            ISSUE_INTAKE_PHRASE = $issueIntakePhrase
        }
}
Add-ManagedMarkdownSectionIfMissing `
    -Path $customerAgentsPath `
    -StartMarker $managedIssueIntakeStartMarker `
    -EndMarker $managedIssueIntakeEndMarker `
    -Section $managedIssueAgentsSection

$customerGitignorePath = Join-Path $customerRoot '.gitignore'
if (-not (Test-Path $customerGitignorePath)) {
    Copy-Item -Path $gitignoreTemplate -Destination $customerGitignorePath
}

$customerTasksPath = Join-Path $customerRoot '.vscode/tasks.json'
Sync-CodexTaskTemplate -TemplatePath $tasksTemplate -TargetPath $customerTasksPath

foreach ($issueTemplateFile in @('README.md', 'request.md', 'analysis.md', 'worklog.md')) {
    $sourceIssueTemplatePath = Join-Path $issueTemplateRoot $issueTemplateFile
    $targetIssueTemplatePath = Join-Path (Join-Path $customerRoot 'issues/_template') $issueTemplateFile
    if (-not (Test-Path $targetIssueTemplatePath)) {
        Copy-Item -Path $sourceIssueTemplatePath -Destination $targetIssueTemplatePath
    }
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
        $customerGitRoot = Join-Path $customerRoot 'git'
        if (-not (Test-Path $customerGitRoot)) {
            New-Item -ItemType Directory -Path $customerGitRoot -Force | Out-Null
        }

        $bareRemotePath = Join-Path $customerGitRoot "$module.git"
        if (-not (Test-Path (Join-Path $bareRemotePath 'HEAD'))) {
            Invoke-Git -ArgumentList @('init', '--bare', $bareRemotePath)
        }
        Invoke-Git -ArgumentList @('--git-dir', $bareRemotePath, 'symbolic-ref', 'HEAD', 'refs/heads/main')

        $gitDir = Join-Path $modulePath '.git'
        if (-not (Test-Path $gitDir)) {
            Invoke-Git -ArgumentList @('-C', $modulePath, 'init')
            Invoke-Git -ArgumentList @('-C', $modulePath, 'branch', '-M', 'main')
            Invoke-Git -ArgumentList @('-C', $modulePath, 'add', 'README.md', '.gitignore')
            Invoke-Git -ArgumentList @('-C', $modulePath, 'commit', '-m', "docs: initialize $($customerEntry.code) $module workspace")
        }

        $originUrl = Get-GitRemoteUrl -RepoPath $modulePath -RemoteName 'origin'
        if ([string]::IsNullOrWhiteSpace($originUrl)) {
            Invoke-Git -ArgumentList @('-C', $modulePath, 'remote', 'add', 'origin', $bareRemotePath)
        }
        else {
            Invoke-Git -ArgumentList @('-C', $modulePath, 'remote', 'set-url', 'origin', $bareRemotePath)
        }

        Invoke-Git -ArgumentList @('-C', $modulePath, 'push', '-u', 'origin', 'main')
    }
}

Write-Output ("Customer workspace ready: {0}" -f $customerRoot)
