param(
    [string]$Root = (Resolve-Path (Join-Path (& { if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path } }) '..')).Path
)

$ErrorActionPreference = 'Stop'

function Assert-GitIgnored {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Root,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath
    )

    git -C $Root check-ignore -q -- $RelativePath
    if ($LASTEXITCODE -ne 0) {
        throw "Expected path to be ignored by root .gitignore: $RelativePath"
    }
}

function Assert-CommandFails {
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock]$Command,

        [Parameter(Mandatory = $true)]
        [string]$Label,

        [string]$ExpectedMessagePattern = ''
    )

    $failed = $false
    $message = ''
    try {
        & $Command
    }
    catch {
        $failed = $true
        $message = $_.Exception.Message
    }

    if (-not $failed) {
        throw "Expected command to fail: $Label"
    }

    if ($ExpectedMessagePattern -and $message -notmatch $ExpectedMessagePattern) {
        throw "Expected command failure for '$Label' to match '$ExpectedMessagePattern', got: $message"
    }
}

function Assert-FileContains {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string[]]$ExpectedText,

        [Parameter(Mandatory = $true)]
        [string]$Label
    )

    if (-not (Test-Path $Path)) {
        throw "$Label missing: $Path"
    }

    $text = Get-Content -Path $Path -Raw -Encoding UTF8
    foreach ($expected in $ExpectedText) {
        if ($text -notmatch [regex]::Escape($expected)) {
            throw "$Label missing expected section or placeholder text '$expected': $Path"
        }
    }
}

function Assert-TextOccurrenceCount {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Text,

        [Parameter(Mandatory = $true)]
        [string]$Needle,

        [Parameter(Mandatory = $true)]
        [int]$ExpectedCount,

        [Parameter(Mandatory = $true)]
        [string]$Label
    )

    $actualCount = ([regex]::Matches($Text, [regex]::Escape($Needle))).Count
    if ($actualCount -ne $ExpectedCount) {
        throw "$Label expected '$Needle' to appear $ExpectedCount time(s), found $actualCount."
    }
}

function Assert-ManagedIssueIntakeSection {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string[]]$ExpectedText,

        [Parameter(Mandatory = $true)]
        [string]$Label
    )

    Assert-FileContains -Path $Path -ExpectedText $ExpectedText -Label $Label

    $text = Get-Content -Path $Path -Raw -Encoding UTF8
    Assert-TextOccurrenceCount -Text $text -Needle '<!-- DXT: issue-intake:start -->' -ExpectedCount 1 -Label $Label
    Assert-TextOccurrenceCount -Text $text -Needle '<!-- DXT: issue-intake:end -->' -ExpectedCount 1 -Label $Label

    return $text
}

function Assert-CodexAutoTask {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Label
    )

    if (-not (Test-Path $Path)) {
        throw "$Label tasks.json missing: $Path"
    }

    $tasksFile = Get-Content -Path $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    $codexTask = $tasksFile.tasks | Where-Object { $_.label -eq 'Start Codex' } | Select-Object -First 1
    if (-not $codexTask) {
        throw "$Label does not define the Start Codex task."
    }

    if ($codexTask.command -ne 'powershell') {
        throw "$Label Start Codex task should launch through powershell, found: $($codexTask.command)"
    }

    $codexTaskArgsText = [string]::Join(' ', [string[]]$codexTask.args)
    if ($codexTaskArgsText -notmatch '(^|[ ;])codex($|[ ;])') {
        throw "$Label Start Codex task args should execute codex."
    }

    if ($codexTask.isBackground -ne $true) {
        throw "$Label Start Codex task should be marked as a background task."
    }

    if ($codexTask.runOptions.runOn -ne 'folderOpen') {
        throw "$Label Start Codex task should run on folderOpen, found: $($codexTask.runOptions.runOn)"
    }

    if ($codexTask.options.cwd -ne '${workspaceFolder}') {
        throw "$Label Start Codex task cwd should be the workspace folder, found: $($codexTask.options.cwd)"
    }

    $matcher = $codexTask.problemMatcher | Select-Object -First 1
    if (-not $matcher.background.activeOnStart) {
        throw "$Label Start Codex task should define an active background problem matcher."
    }

    if ($matcher.background.beginsPattern -ne '^DXT_CODEX_TASK_BEGIN$') {
        throw "$Label Start Codex task beginsPattern mismatch: $($matcher.background.beginsPattern)"
    }

    if ($matcher.background.endsPattern -ne '^DXT_CODEX_TASK_READY$') {
        throw "$Label Start Codex task endsPattern mismatch: $($matcher.background.endsPattern)"
    }

    if ($codexTask.presentation.showReuseMessage -ne $false) {
        throw "$Label Start Codex task should hide the task reuse message."
    }
}

function New-SmokeRoot {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceRoot,

        [Parameter(Mandatory = $true)]
        [string]$TargetRoot
    )

    New-Item -ItemType Directory -Path $TargetRoot -Force | Out-Null
    Copy-Item -Path (Join-Path $SourceRoot '.gitignore') -Destination (Join-Path $TargetRoot '.gitignore')
    Copy-Item -Path (Join-Path $SourceRoot 'templates') -Destination (Join-Path $TargetRoot 'templates') -Recurse
    Copy-Item -Path (Join-Path $SourceRoot 'scripts') -Destination (Join-Path $TargetRoot 'scripts') -Recurse
    New-Item -ItemType Directory -Path (Join-Path $TargetRoot 'config') -Force | Out-Null
}

$originalAuthorName = $env:GIT_AUTHOR_NAME
$originalAuthorEmail = $env:GIT_AUTHOR_EMAIL
$originalCommitterName = $env:GIT_COMMITTER_NAME
$originalCommitterEmail = $env:GIT_COMMITTER_EMAIL
$originalPath = $env:PATH
$originalFakeCodeOutput = $env:DXT_FAKE_CODE_OUTPUT

$env:GIT_AUTHOR_NAME = 'DXT Smoke Test'
$env:GIT_AUTHOR_EMAIL = 'dxt-smoke@example.invalid'
$env:GIT_COMMITTER_NAME = 'DXT Smoke Test'
$env:GIT_COMMITTER_EMAIL = 'dxt-smoke@example.invalid'

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('dxt-workflow-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

try {
    Copy-Item -Path (Join-Path $Root '.gitignore') -Destination (Join-Path $tempRoot '.gitignore')
    Copy-Item -Path (Join-Path $Root 'config') -Destination (Join-Path $tempRoot 'config') -Recurse
    Copy-Item -Path (Join-Path $Root 'templates') -Destination (Join-Path $tempRoot 'templates') -Recurse
    Copy-Item -Path (Join-Path $Root 'scripts') -Destination (Join-Path $tempRoot 'scripts') -Recurse
    git -C $tempRoot init | Out-Null

    $policyPath = Join-Path $tempRoot 'config\policies\default_policy.json'
    if (-not (Test-Path $policyPath)) {
        throw "Default policy config missing: $policyPath"
    }

    $policy = Get-Content -Path $policyPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($policy.levels.L6.defaultDecision -ne 'blocked') {
        throw "Expected L6 policy default decision to be blocked."
    }

    $smokeConfig = Get-Content -Path (Join-Path $tempRoot 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $pulmuoneConfig = $smokeConfig.customers | Where-Object { $_.code -eq 'pulmuone' } | Select-Object -First 1
    if ($pulmuoneConfig.knowledgeNamespace -ne 'pulmuone' -or $pulmuoneConfig.memoryNamespace -ne 'pulmuone') {
        throw "Customer namespace metadata missing for pulmuone."
    }

    if (-not ($pulmuoneConfig.allowedActions -contains 'read_code')) {
        throw "Expected pulmuone allowedActions to include read_code."
    }

    if (-not ($pulmuoneConfig.blockedActions -contains 'production_access')) {
        throw "Expected pulmuone blockedActions to include production_access."
    }

    Assert-GitIgnored -Root $tempRoot -RelativePath '.understand-anything/root-graph.json'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'siemens/knowledge_base/.understand-anything/knowledge-graph.json'

    $badCustomerRoot = Join-Path $tempRoot 'bad-customer-config'
    New-SmokeRoot -SourceRoot $tempRoot -TargetRoot $badCustomerRoot
    @'
{
  "customers": [
    {
      "code": "bad/escape",
      "displayName": "Bad Customer",
      "modules": ["awc"],
      "launcher": "open-bad.cmd"
    }
  ]
}
'@ | Set-Content -Path (Join-Path $badCustomerRoot 'config\customers.json') -Encoding UTF8
    Assert-CommandFails -Label 'customer code with path separator' -Command {
        & (Join-Path $badCustomerRoot 'scripts\New-CustomerWorkspace.ps1') -Customer 'bad/escape' -Root $badCustomerRoot
    }

    $badIssueCustomerCases = @(
        @{
            Code = '.'
            Label = 'customer code current directory segment'
        },
        @{
            Code = 'CON'
            Label = 'customer code Windows device name'
        },
        @{
            Code = 'abc.'
            Label = 'customer code trailing dot'
        }
    )
    foreach ($badIssueCustomerCase in $badIssueCustomerCases) {
        $badIssueCustomerRoot = Join-Path $tempRoot ('bad-issue-customer-' + ($badIssueCustomerCase.Label -replace '[^A-Za-z0-9]+', '-').Trim('-'))
        New-SmokeRoot -SourceRoot $tempRoot -TargetRoot $badIssueCustomerRoot
        @{
            customers = @(
                @{
                    code = $badIssueCustomerCase.Code
                    displayName = 'Bad Issue Customer'
                    modules = @('awc')
                    launcher = 'open-bad-issue.cmd'
                }
            )
        } | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $badIssueCustomerRoot 'config\customers.json') -Encoding UTF8

        Assert-CommandFails `
            -Label $badIssueCustomerCase.Label `
            -ExpectedMessagePattern 'Customer code must be a safe path segment' `
            -Command {
                & (Join-Path $badIssueCustomerRoot 'scripts\New-CustomerIssue.ps1') `
                    -Customer $badIssueCustomerCase.Code `
                    -Summary 'Bad issue customer' `
                    -Root $badIssueCustomerRoot
            }
    }

    $badModuleRoot = Join-Path $tempRoot 'bad-module-config'
    New-SmokeRoot -SourceRoot $tempRoot -TargetRoot $badModuleRoot
    @'
{
  "customers": [
    {
      "code": "badmodule",
      "displayName": "Bad Module",
      "modules": ["../escape"],
      "launcher": "open-badmodule.cmd"
    }
  ]
}
'@ | Set-Content -Path (Join-Path $badModuleRoot 'config\customers.json') -Encoding UTF8
    Assert-CommandFails -Label 'module name with path traversal' -Command {
        & (Join-Path $badModuleRoot 'scripts\New-CustomerWorkspace.ps1') -Customer 'badmodule' -Root $badModuleRoot
    }

    $badLauncherRoot = Join-Path $tempRoot 'bad-launcher-config'
    New-SmokeRoot -SourceRoot $tempRoot -TargetRoot $badLauncherRoot
    @'
{
  "customers": [
    {
      "code": "badlauncher",
      "displayName": "Bad Launcher",
      "modules": ["awc"],
      "launcher": "../open-bad.cmd"
    }
  ]
}
'@ | Set-Content -Path (Join-Path $badLauncherRoot 'config\customers.json') -Encoding UTF8
    Assert-CommandFails -Label 'launcher name with path traversal' -Command {
        & (Join-Path $badLauncherRoot 'scripts\Write-CustomerLaunchers.ps1') -Root $badLauncherRoot
    }

    $rollbackRoot = Join-Path $tempRoot 'rollback-issue-config'
    New-SmokeRoot -SourceRoot $tempRoot -TargetRoot $rollbackRoot
    @'
{
  "customers": [
    {
      "code": "rollback",
      "displayName": "Rollback Customer",
      "modules": ["awc"],
      "launcher": "open-rollback.cmd"
    }
  ]
}
'@ | Set-Content -Path (Join-Path $rollbackRoot 'config\customers.json') -Encoding UTF8
    $rollbackTempPath = Join-Path $rollbackRoot 'customers\rollback\issues\_temp'
    $rollbackTemplateReadmePath = Join-Path $rollbackRoot 'customers\rollback\issues\_template\README.md'
    New-Item -ItemType Directory -Path $rollbackTempPath -Force | Out-Null
    New-Item -ItemType Directory -Path $rollbackTemplateReadmePath -Force | Out-Null
    $rollbackInputText = 'Rollback intake must return to temp.'
    Set-Content -Path (Join-Path $rollbackTempPath 'input.log') -Value $rollbackInputText -Encoding UTF8 -NoNewline

    Assert-CommandFails -Label 'issue creation rolls back moved temp files after markdown generation failure' -Command {
        & (Join-Path $rollbackRoot 'scripts\New-CustomerIssue.ps1') `
            -Customer rollback `
            -Summary 'Rollback check' `
            -Root $rollbackRoot `
            -Date '2026-06-30'
    }

    $rollbackInputPath = Join-Path $rollbackTempPath 'input.log'
    if (-not (Test-Path $rollbackTempPath)) {
        throw "Issue temp folder was removed during failed issue rollback: $rollbackTempPath"
    }

    if (-not (Test-Path $rollbackInputPath)) {
        throw "Moved issue intake file was not restored after failed issue creation: $rollbackInputPath"
    }

    $actualRollbackInputText = Get-Content -Path $rollbackInputPath -Raw -Encoding UTF8
    if ($actualRollbackInputText -ne $rollbackInputText) {
        throw "Restored issue intake file content changed during rollback: $rollbackInputPath"
    }

    $rollbackIssuePath = Join-Path $rollbackRoot 'customers\rollback\issues\2026-06-30-rollback-check'
    if (Test-Path $rollbackIssuePath) {
        throw "Failed issue creation left an incomplete issue folder: $rollbackIssuePath"
    }

    $customLauncherPath = Join-Path $tempRoot 'scripts\open-custom.cmd'
    Set-Content -Path $customLauncherPath -Value '@echo off
rem Custom helper that also calls Open-CustomerWorkspace.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Open-CustomerWorkspace.ps1" -Customer "pulmuone"
' -Encoding ASCII

    & (Join-Path $tempRoot 'scripts\Write-CustomerLaunchers.ps1') -Root $tempRoot
    if (-not (Test-Path $customLauncherPath)) {
        throw "Custom open-*.cmd launcher was removed unexpectedly: $customLauncherPath"
    }

    & (Join-Path $tempRoot 'scripts\New-SiemensWorkspace.ps1') -Root $tempRoot
    $siemensIndexPath = Join-Path $tempRoot 'siemens\knowledge_base\index.md'
    $customSiemensIndex = '# Curated Siemens index must be preserved.'
    Set-Content -Path $siemensIndexPath -Value $customSiemensIndex -Encoding UTF8
    & (Join-Path $tempRoot 'scripts\New-SiemensWorkspace.ps1') -Root $tempRoot

    $actualSiemensIndex = (Get-Content -Path $siemensIndexPath -Raw -Encoding UTF8).Trim()
    if ($actualSiemensIndex -ne $customSiemensIndex) {
        throw "Existing Siemens knowledge file was overwritten unexpectedly: $siemensIndexPath"
    }

    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot -InitializeGit

    $managedIssueIntakeStartMarker = '<!-- DXT: issue-intake:start -->'
    $managedIssueIntakeEndMarker = '<!-- DXT: issue-intake:end -->'
    $customerReadmePath = Join-Path $tempRoot 'customers\pulmuone\README.md'
    $customerAgentsPath = Join-Path $tempRoot 'customers\pulmuone\AGENTS.md'
    $generatedCustomerReadme = Get-Content -LiteralPath $customerReadmePath -Raw -Encoding UTF8
    $generatedCustomerAgents = Get-Content -LiteralPath $customerAgentsPath -Raw -Encoding UTF8
    $managedIssueSectionPattern = '(?s)' + [regex]::Escape($managedIssueIntakeStartMarker) + '.*?' + [regex]::Escape($managedIssueIntakeEndMarker)
    $generatedIssueIntakePhrase = [string]::Concat([char]0xC774, [char]0xC288, ' ', [char]0xB9CC, [char]0xB4E4, [char]0xC5B4, [char]0xC918)
    $customerReadmeTemplateText = Get-Content -LiteralPath (Join-Path $tempRoot 'templates\customer\README.md') -Raw -Encoding UTF8
    $customerAgentsTemplateText = Get-Content -LiteralPath (Join-Path $tempRoot 'templates\customer\AGENTS.md') -Raw -Encoding UTF8
    $canonicalReadmeIssueSection = [regex]::Match($customerReadmeTemplateText, $managedIssueSectionPattern).Value.Replace('{{ISSUE_INTAKE_PHRASE}}', $generatedIssueIntakePhrase)
    $canonicalAgentsIssueSection = [regex]::Match($customerAgentsTemplateText, $managedIssueSectionPattern).Value

    $markerFreeReadmeContent = 'Marker-free custom customer README must be preserved exactly.'
    $markerFreeAgentsContent = 'Marker-free custom customer AGENTS must be preserved exactly.'
    Set-Content -LiteralPath $customerReadmePath -Value $markerFreeReadmeContent -Encoding UTF8 -NoNewline
    Set-Content -LiteralPath $customerAgentsPath -Value $markerFreeAgentsContent -Encoding UTF8 -NoNewline
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot

    $markerFreeFixtures = @(
        @{
            Path = $customerReadmePath
            Label = 'Marker-free customer README append synchronization'
            CustomContent = $markerFreeReadmeContent
            CanonicalSection = $canonicalReadmeIssueSection
        },
        @{
            Path = $customerAgentsPath
            Label = 'Marker-free customer AGENTS append synchronization'
            CustomContent = $markerFreeAgentsContent
            CanonicalSection = $canonicalAgentsIssueSection
        }
    )
    foreach ($markerFreeFixture in $markerFreeFixtures) {
        $markerFreeTextAfterAppend = Get-Content -LiteralPath $markerFreeFixture.Path -Raw -Encoding UTF8
        if ($markerFreeTextAfterAppend.Length -lt $markerFreeFixture.CustomContent.Length -or
            [string]::CompareOrdinal($markerFreeTextAfterAppend.Substring(0, $markerFreeFixture.CustomContent.Length), $markerFreeFixture.CustomContent) -ne 0) {
            throw "$($markerFreeFixture.Label) did not preserve custom content."
        }
        Assert-TextOccurrenceCount -Text $markerFreeTextAfterAppend -Needle $managedIssueIntakeStartMarker -ExpectedCount 1 -Label $markerFreeFixture.Label
        Assert-TextOccurrenceCount -Text $markerFreeTextAfterAppend -Needle $managedIssueIntakeEndMarker -ExpectedCount 1 -Label $markerFreeFixture.Label
        $markerFreeCanonicalSection = [regex]::Match($markerFreeTextAfterAppend, $managedIssueSectionPattern).Value
        if ($markerFreeCanonicalSection -cne $markerFreeFixture.CanonicalSection) {
            throw "$($markerFreeFixture.Label) did not append the exact canonical lifecycle section."
        }
        $markerFreeFixture.BytesAfterAppend = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($markerFreeFixture.Path))
    }

    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
    foreach ($markerFreeFixture in $markerFreeFixtures) {
        if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($markerFreeFixture.Path)) -cne $markerFreeFixture.BytesAfterAppend) {
            throw "Second workspace generation changed $($markerFreeFixture.Label) bytes."
        }
    }
    Set-Content -LiteralPath $customerReadmePath -Value $generatedCustomerReadme -Encoding UTF8 -NoNewline
    Set-Content -LiteralPath $customerAgentsPath -Value $generatedCustomerAgents -Encoding UTF8 -NoNewline

    $invalidMarkerCases = @(
        @{
            Label = 'unbalanced managed issue markers'
            Text = $generatedCustomerReadme.Replace($managedIssueIntakeEndMarker, '')
        },
        @{
            Label = 'duplicate managed issue markers'
            Text = $generatedCustomerReadme + [Environment]::NewLine + $generatedCustomerReadme
        },
        @{
            Label = 'reversed managed issue markers'
            Text = $generatedCustomerReadme.Replace($managedIssueIntakeStartMarker, 'DXT_MANAGED_START').Replace($managedIssueIntakeEndMarker, $managedIssueIntakeStartMarker).Replace('DXT_MANAGED_START', $managedIssueIntakeEndMarker)
        }
    )
    foreach ($invalidMarkerCase in $invalidMarkerCases) {
        Set-Content -LiteralPath $customerReadmePath -Value $invalidMarkerCase.Text -Encoding UTF8 -NoNewline
        Assert-CommandFails `
            -Label $invalidMarkerCase.Label `
            -ExpectedMessagePattern 'Managed issue section markers are invalid' `
            -Command {
                & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
            }
        $readmeAfterRejectedSync = Get-Content -LiteralPath $customerReadmePath -Raw -Encoding UTF8
        if ($readmeAfterRejectedSync -ne $invalidMarkerCase.Text) {
            throw "Rejected managed issue section synchronization changed malformed content: $customerReadmePath"
        }
    }
    Set-Content -LiteralPath $customerReadmePath -Value $generatedCustomerReadme -Encoding UTF8 -NoNewline

    $caseOnlyCustomerReadme = $generatedCustomerReadme.Replace('## Issue Lifecycle', '## issue Lifecycle')
    Set-Content -LiteralPath $customerReadmePath -Value $caseOnlyCustomerReadme -Encoding UTF8 -NoNewline
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
    $customerReadmeAfterCaseSync = Get-Content -LiteralPath $customerReadmePath -Raw -Encoding UTF8
    $caseSynchronizedReadmeSection = [regex]::Match($customerReadmeAfterCaseSync, $managedIssueSectionPattern).Value
    if ($caseSynchronizedReadmeSection -cne $canonicalReadmeIssueSection) {
        throw 'Customer README case-only stale lifecycle section was not rewritten to the exact canonical section.'
    }

    if (-not (Test-Path $customerAgentsPath)) {
        throw "Customer AGENTS.md was not generated: $customerAgentsPath"
    }

    $customerAgentsText = Get-Content -Path $customerAgentsPath -Raw -Encoding UTF8
    if ($customerAgentsText -notmatch 'one customer workspace per Codex session') {
        throw "Customer AGENTS.md does not include one-customer-per-session guidance."
    }

    $readmeIssueIntakeExpectedText = @(
        'issues/_temp',
        'issues/closed',
        'issues/canceled',
        'active issues directly under `issues`',
        'scripts/Set-CustomerIssueStatus.ps1',
        '-Status Closed',
        '-Status Canceled',
        'non-empty `-Reason`',
        'Do not reopen or reclassify',
        'new issue through `_temp`'
    )
    $agentsIssueIntakeExpectedText = @(
        'scripts/New-CustomerIssue.ps1',
        'scripts/Set-CustomerIssueStatus.ps1',
        '-Status Closed',
        '-Status Canceled',
        '-Reason',
        'Do not reopen or reclassify'
    )
    Assert-FileContains `
        -Path (Join-Path $Root 'README.md') `
        -ExpectedText @(
            'scripts/Set-CustomerIssueStatus.ps1',
            '-Status Closed',
            '-Status Canceled',
            'non-empty reason',
            'Archived issues are not reopened or reclassified'
        ) `
        -Label 'Root issue lifecycle documentation'
    Assert-FileContains `
        -Path $customerReadmePath `
        -ExpectedText $readmeIssueIntakeExpectedText `
        -Label 'Generated customer README issue intake section'
    Assert-FileContains `
        -Path $customerAgentsPath `
        -ExpectedText $agentsIssueIntakeExpectedText `
        -Label 'Generated customer AGENTS issue intake section'

    $issueTempPath = Join-Path $tempRoot 'customers\pulmuone\issues\_temp'
    $issueTemplatePath = Join-Path $tempRoot 'customers\pulmuone\issues\_template'
    if (-not (Test-Path $issueTempPath)) {
        throw "Customer issue temp folder was not generated: $issueTempPath"
    }
    if (-not (Test-Path $issueTemplatePath)) {
        throw "Customer issue template folder was not generated: $issueTemplatePath"
    }
    foreach ($archiveFolder in @('closed', 'canceled')) {
        $archivePath = Join-Path $tempRoot "customers\pulmuone\issues\$archiveFolder"
        if (-not (Test-Path -LiteralPath $archivePath -PathType Container)) {
            throw "Customer issue archive folder was not generated: $archivePath"
        }
    }
    foreach ($unsupportedFolder in @('open', 'waiting')) {
        $unsupportedPath = Join-Path $tempRoot "customers\pulmuone\issues\$unsupportedFolder"
        if (Test-Path -LiteralPath $unsupportedPath) {
            throw "Unsupported issue status folder was generated: $unsupportedPath"
        }
    }
    foreach ($templateFile in @('README.md', 'request.md', 'analysis.md', 'worklog.md')) {
        $path = Join-Path $issueTemplatePath $templateFile
        if (-not (Test-Path $path)) {
            throw "Customer issue template file missing: $path"
        }
    }

    $issueTemplateExpectations = @{
        'README.md' = @('## Source Files', '## Request', '## Analysis', '## Worklog')
        'request.md' = @('## Source Files', '## Raw Request', '## Expected Behavior', '## Actual Behavior', '## Impact')
        'analysis.md' = @('## Affected Modules', '## Evidence', '## Decisions', '## Validation')
        'worklog.md' = @('## Dated Entries', '## Decisions', '## Validation')
    }
    foreach ($templateName in $issueTemplateExpectations.Keys) {
        Assert-FileContains `
            -Path (Join-Path $issueTemplatePath $templateName) `
            -ExpectedText $issueTemplateExpectations[$templateName] `
            -Label "Customer issue template $templateName"
    }

    $customerSpecificRequestTemplate = @'
# {{ISSUE_TITLE}}

Escaped placeholder: {{ISSUE_TITLE}}
Raw token ISSUE_TITLE must stay literal.

## Source Files

- `source/`:

## Raw Request

{{REQUEST_TEXT}}
'@
    Set-Content -Path (Join-Path $issueTemplatePath 'request.md') -Value $customerSpecificRequestTemplate -Encoding UTF8 -NoNewline

    $issueTempInputPath = Join-Path $issueTempPath 'input.log'
    $issueTempInputText = 'SendMail failed during smoke intake.'
    $issueRequestText = 'Customer reported SendMail failure.'
    $issueAnalysisText = 'Log files indicate a mail dispatch failure with literal {{ISSUE_TITLE}} from customer notes.'
    $issueWorklogText = '- Created issue from temp intake.'
    Set-Content -Path $issueTempInputPath -Value $issueTempInputText -Encoding UTF8 -NoNewline
    & (Join-Path $tempRoot 'scripts\New-CustomerIssue.ps1') `
        -Customer pulmuone `
        -Summary 'SendMail error' `
        -RequestText $issueRequestText `
        -AnalysisText $issueAnalysisText `
        -WorklogText $issueWorklogText `
        -Root $tempRoot `
        -Date '2026-06-30'

    $createdIssuePath = Join-Path $tempRoot 'customers\pulmuone\issues\2026-06-30-sendmail-error'
    if (-not (Test-Path $createdIssuePath)) {
        throw "Customer issue folder was not generated: $createdIssuePath"
    }

    foreach ($issueFile in @('README.md', 'request.md', 'analysis.md', 'worklog.md')) {
        $path = Join-Path $createdIssuePath $issueFile
        if (-not (Test-Path $path)) {
            throw "Customer issue file missing: $path"
        }
    }

    if (-not (Test-Path (Join-Path $createdIssuePath 'source\input.log'))) {
        throw "Customer issue source input was not moved into the issue folder."
    }

    $createdIssueInputText = Get-Content -Path (Join-Path $createdIssuePath 'source\input.log') -Raw -Encoding UTF8
    if ($createdIssueInputText -ne $issueTempInputText) {
        throw "Customer issue source input content changed after move."
    }

    if (-not (Test-Path (Join-Path $createdIssuePath 'evidence') -PathType Container)) {
        throw "Customer issue evidence folder was not generated."
    }

    if (@(Get-ChildItem -Path $issueTempPath -Force).Count -ne 0) {
        throw "Customer issue temp folder was not emptied after issue creation: $issueTempPath"
    }

    Assert-FileContains `
        -Path (Join-Path $createdIssuePath 'README.md') `
        -ExpectedText @('SendMail error', 'pulmuone', '2026-06-30') `
        -Label 'Customer issue README'
    Assert-FileContains `
        -Path (Join-Path $createdIssuePath 'request.md') `
        -ExpectedText @('SendMail error', $issueRequestText) `
        -Label 'Customer issue request'
    $createdRequestText = Get-Content -Path (Join-Path $createdIssuePath 'request.md') -Raw -Encoding UTF8
    if ($createdRequestText -notmatch [regex]::Escape('Escaped placeholder: SendMail error')) {
        throw "Customer issue request did not replace explicit ISSUE_TITLE placeholder."
    }

    if ($createdRequestText -notmatch [regex]::Escape('Raw token ISSUE_TITLE must stay literal.')) {
        throw "Customer issue request replaced raw ISSUE_TITLE text outside braces."
    }

    if ($createdRequestText -match [regex]::Escape('Raw token SendMail error must stay literal.')) {
        throw "Customer issue request contains evidence of raw ISSUE_TITLE replacement."
    }

    Assert-FileContains `
        -Path (Join-Path $createdIssuePath 'analysis.md') `
        -ExpectedText @('SendMail error', $issueAnalysisText) `
        -Label 'Customer issue analysis'
    $createdAnalysisText = Get-Content -Path (Join-Path $createdIssuePath 'analysis.md') -Raw -Encoding UTF8
    $analysisExpectedPattern = '## Findings\r?\n\r?\n' + [regex]::Escape($issueAnalysisText)
    if ($createdAnalysisText -notmatch $analysisExpectedPattern) {
        throw "Customer issue analysis did not preserve placeholder-shaped text in user-provided analysis content."
    }

    $analysisCascadedText = $issueAnalysisText.Replace('{{ISSUE_TITLE}}', 'SendMail error')
    $analysisCascadedPattern = '## Findings\r?\n\r?\n' + [regex]::Escape($analysisCascadedText)
    if ($createdAnalysisText -match $analysisCascadedPattern) {
        throw "Customer issue analysis replaced placeholder-shaped text inside user-provided analysis content."
    }

    Assert-FileContains `
        -Path (Join-Path $createdIssuePath 'worklog.md') `
        -ExpectedText @('SendMail error', $issueWorklogText) `
        -Label 'Customer issue worklog'

    $closeReason = 'Mail dispatch fix was validated.'
    & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') `
        -Customer pulmuone `
        -Issue '2026-06-30-sendmail-error' `
        -Status Closed `
        -Reason $closeReason `
        -Date '2026-07-11' `
        -Root $tempRoot

    $closedIssuePath = Join-Path $tempRoot 'customers\pulmuone\issues\closed\2026-06-30-sendmail-error'
    if (Test-Path $createdIssuePath) {
        throw "Closed issue remained in the active issue root: $createdIssuePath"
    }
    Assert-FileContains `
        -Path (Join-Path $closedIssuePath 'README.md') `
        -ExpectedText @('- Status: Closed', '- Processed: 2026-07-11', "- Reason: $closeReason") `
        -Label 'Closed customer issue README'

    $closedReadmeText = Get-Content -LiteralPath (Join-Path $closedIssuePath 'README.md') -Raw -Encoding UTF8
    Assert-TextOccurrenceCount -Text $closedReadmeText -Needle '- Status:' -ExpectedCount 1 -Label 'Closed customer issue README'
    Assert-TextOccurrenceCount -Text $closedReadmeText -Needle '- Processed:' -ExpectedCount 1 -Label 'Closed customer issue README'
    Assert-TextOccurrenceCount -Text $closedReadmeText -Needle '- Reason:' -ExpectedCount 1 -Label 'Closed customer issue README'

    $secondIssueTempInputText = 'Second SendMail intake must use a suffixed folder.'
    Set-Content -Path $issueTempInputPath -Value $secondIssueTempInputText -Encoding UTF8 -NoNewline
    & (Join-Path $tempRoot 'scripts\New-CustomerIssue.ps1') `
        -Customer pulmuone `
        -Summary 'SendMail error' `
        -RequestText 'Customer reported another SendMail failure.' `
        -Root $tempRoot `
        -Date '2026-06-30'

    $secondIssuePath = Join-Path $tempRoot 'customers\pulmuone\issues\2026-06-30-sendmail-error-02'
    if (-not (Test-Path $secondIssuePath)) {
        throw "Customer issue suffix folder was not generated for duplicate summary/date: $secondIssuePath"
    }

    $secondIssueInputPath = Join-Path $secondIssuePath 'source\input.log'
    if (-not (Test-Path $secondIssueInputPath)) {
        throw "Customer issue suffix source input was not moved into the issue folder."
    }

    $secondIssueInputText = Get-Content -Path $secondIssueInputPath -Raw -Encoding UTF8
    if ($secondIssueInputText -ne $secondIssueTempInputText) {
        throw "Customer issue suffix source input content changed after move."
    }

    if (-not (Test-Path (Join-Path $secondIssuePath 'evidence') -PathType Container)) {
        throw "Customer issue suffix evidence folder was not generated."
    }

    if (@(Get-ChildItem -Path $issueTempPath -Force).Count -ne 0) {
        throw "Customer issue temp folder was not emptied after duplicate issue creation: $issueTempPath"
    }

    & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') `
        -Customer pulmuone `
        -Issue '2026-06-30-sendmail-error-02' `
        -Status Canceled `
        -Reason 'Duplicate request was canceled.' `
        -Date '2026-07-11' `
        -Root $tempRoot

    Set-Content -Path $issueTempInputPath -Value 'Third SendMail intake.' -Encoding UTF8 -NoNewline
    & (Join-Path $tempRoot 'scripts\New-CustomerIssue.ps1') `
        -Customer pulmuone `
        -Summary 'SendMail error' `
        -Root $tempRoot `
        -Date '2026-06-30'

    $thirdIssuePath = Join-Path $tempRoot 'customers\pulmuone\issues\2026-06-30-sendmail-error-03'
    if (-not (Test-Path -LiteralPath $thirdIssuePath -PathType Container)) {
        throw "Issue creation reused a name from closed or canceled archives: $thirdIssuePath"
    }

    $cancelIssueName = '2026-07-01-canceled-smoke-issue'
    $cancelIssuePath = Join-Path $tempRoot "customers\pulmuone\issues\$cancelIssueName"
    New-Item -ItemType Directory -Path $cancelIssuePath | Out-Null
    @'
# Canceled smoke issue

- Customer: `pulmuone`
- Created: `2026-07-01`
- Status: Open
'@ | Set-Content -LiteralPath (Join-Path $cancelIssuePath 'README.md') -Encoding UTF8 -NoNewline

    & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') `
        -Customer pulmuone `
        -Issue $cancelIssueName `
        -Status Canceled `
        -Reason 'Request was withdrawn.' `
        -Date '2026-07-11' `
        -Root $tempRoot

    $canceledIssuePath = Join-Path $tempRoot "customers\pulmuone\issues\canceled\$cancelIssueName"
    Assert-FileContains `
        -Path (Join-Path $canceledIssuePath 'README.md') `
        -ExpectedText @('- Status: Canceled', '- Processed: 2026-07-11', '- Reason: Request was withdrawn.') `
        -Label 'Canceled customer issue README'

    $staleMetadataIssueName = '2026-07-01-stale-disposition-metadata'
    $staleMetadataIssuePath = Join-Path $tempRoot "customers\pulmuone\issues\$staleMetadataIssueName"
    $staleMetadataOriginalReadme = "# Stale disposition metadata`n`n- Customer: ``pulmuone```n- Status: Open`n- Source files: ``source/```n- Processed: 2026-01-01`n- Reason: This stale metadata must be replaced.`n`n## Analysis`n`n- Reason: This body-level reason bullet must be preserved exactly.`n- Processed: This body-level processed bullet must be preserved exactly.`n"
    $staleMetadataExpectedReadme = "# Stale disposition metadata`n`n- Customer: ``pulmuone```n- Status: Closed`n- Processed: 2026-07-11`n- Reason: Current disposition reason.`n- Source files: ``source/```n`n## Analysis`n`n- Reason: This body-level reason bullet must be preserved exactly.`n- Processed: This body-level processed bullet must be preserved exactly.`n"
    New-Item -ItemType Directory -Path $staleMetadataIssuePath | Out-Null
    Set-Content -LiteralPath (Join-Path $staleMetadataIssuePath 'README.md') -Value $staleMetadataOriginalReadme -Encoding UTF8 -NoNewline

    & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') `
        -Customer pulmuone `
        -Issue $staleMetadataIssueName `
        -Status Closed `
        -Reason 'Current disposition reason.' `
        -Date '2026-07-11' `
        -Root $tempRoot

    $staleMetadataClosedReadmePath = Join-Path $tempRoot "customers\pulmuone\issues\closed\$staleMetadataIssueName\README.md"
    $staleMetadataClosedReadme = Get-Content -LiteralPath $staleMetadataClosedReadmePath -Raw -Encoding UTF8
    if ($staleMetadataClosedReadme -cne $staleMetadataExpectedReadme) {
        throw 'Issue transition did not restrict disposition replacement to the initial metadata block or preserve the README body exactly.'
    }
    $canonicalDispositionPattern = [regex]'(?m)^- Status: Closed\r?\n- Processed: 2026-07-11\r?\n- Reason: Current disposition reason\.$'
    if ($canonicalDispositionPattern.Matches($staleMetadataClosedReadme).Count -ne 1) {
        throw 'Issue transition did not produce exactly one canonical disposition block.'
    }

    $invalidIssueName = '2026-07-02-invalid-transition'
    $invalidIssuePath = Join-Path $tempRoot "customers\pulmuone\issues\$invalidIssueName"
    New-Item -ItemType Directory -Path $invalidIssuePath | Out-Null
    "# Invalid transition`n`n- Status: Open`n" | Set-Content -LiteralPath (Join-Path $invalidIssuePath 'README.md') -Encoding UTF8 -NoNewline

    Assert-CommandFails -Label 'issue status rejects empty reason' -ExpectedMessagePattern 'Reason is required' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $invalidIssueName -Status Closed -Reason ' ' -Root $tempRoot
    }
    Assert-CommandFails -Label 'issue status rejects non-canonical casing' -ExpectedMessagePattern 'Status must be Closed or Canceled' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $invalidIssueName -Status closed -Reason 'Case-sensitive state test.' -Root $tempRoot
    }
    Assert-CommandFails -Label 'issue status rejects invalid state' -ExpectedMessagePattern 'Status must be Closed or Canceled' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $invalidIssueName -Status Completed -Reason 'Invalid state test.' -Root $tempRoot
    }
    Assert-CommandFails -Label 'issue status rejects invalid date' -ExpectedMessagePattern 'Date must use yyyy-MM-dd' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $invalidIssueName -Status Closed -Reason 'Invalid date test.' -Date '2026-02-30' -Root $tempRoot
    }
    Assert-CommandFails -Label 'issue status rejects reserved issue name' -ExpectedMessagePattern 'reserved issue name' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue '_temp' -Status Closed -Reason 'Reserved name test.' -Root $tempRoot
    }
    Assert-CommandFails -Label 'issue status rejects archived issue' -ExpectedMessagePattern 'Active issue not found' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $cancelIssueName -Status Closed -Reason 'No reopen.' -Root $tempRoot
    }
    Assert-CommandFails -Label 'issue status rejects unsafe issue name' -ExpectedMessagePattern 'safe path segment' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue '..\escape' -Status Closed -Reason 'Unsafe path test.' -Root $tempRoot
    }

    if (-not (Test-Path -LiteralPath $invalidIssuePath -PathType Container)) {
        throw 'Rejected transition removed the active issue fixture.'
    }

    $statusValidationRoot = Join-Path $tempRoot 'status-validation-root'
    $statusValidationConfigPath = Join-Path $statusValidationRoot 'config'
    $statusValidationIssuesPath = Join-Path $statusValidationRoot 'customers\pulmuone\issues'
    New-Item -ItemType Directory -Path $statusValidationConfigPath -Force | Out-Null
    New-Item -ItemType Directory -Path $statusValidationIssuesPath -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $tempRoot 'config\customers.json') -Destination (Join-Path $statusValidationConfigPath 'customers.json')

    $invalidSourceStatusFixtures = @(
        @{ Name = '2026-07-02-lowercase-open'; Label = 'lowercase Open status'; Readme = "# Lowercase status`n`n- Status: open`n" },
        @{ Name = '2026-07-02-mixed-case-open'; Label = 'mixed-case Open status'; Readme = "# Mixed-case status`n`n- Status: OpEn`n" },
        @{ Name = '2026-07-02-split-open'; Label = 'split-line Open status'; Readme = "# Split status`n`n- Status:`nOpen`n" },
        @{ Name = '2026-07-02-duplicate-open'; Label = 'duplicate Open status metadata'; Readme = "# Duplicate status`n`n- Status: Open`n- Status: Open`n" }
    )
    foreach ($invalidSourceStatusFixture in $invalidSourceStatusFixtures) {
        $invalidSourceStatusPath = Join-Path $statusValidationIssuesPath $invalidSourceStatusFixture.Name
        $invalidSourceStatusReadmePath = Join-Path $invalidSourceStatusPath 'README.md'
        New-Item -ItemType Directory -Path $invalidSourceStatusPath | Out-Null
        Set-Content -LiteralPath $invalidSourceStatusReadmePath -Value $invalidSourceStatusFixture.Readme -Encoding UTF8 -NoNewline
        $invalidSourceStatusBytes = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($invalidSourceStatusReadmePath))

        Assert-CommandFails `
            -Label "issue status rejects $($invalidSourceStatusFixture.Label)" `
            -ExpectedMessagePattern 'exactly one canonical Open line' `
            -Command {
                & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') `
                    -Customer pulmuone `
                    -Issue $invalidSourceStatusFixture.Name `
                    -Status Closed `
                    -Reason 'Invalid source metadata test.' `
                    -Root $statusValidationRoot
            }

        if (-not (Test-Path -LiteralPath $invalidSourceStatusPath -PathType Container)) {
            throw "Rejected $($invalidSourceStatusFixture.Label) transition removed the active issue."
        }
        if (Test-Path -LiteralPath (Join-Path $statusValidationIssuesPath 'closed')) {
            throw "Rejected $($invalidSourceStatusFixture.Label) transition created the archive directory before README validation completed."
        }
        if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($invalidSourceStatusReadmePath)) -cne $invalidSourceStatusBytes) {
            throw "Rejected $($invalidSourceStatusFixture.Label) transition changed the README."
        }
    }

    $missingReadmeName = '2026-07-03-missing-readme'
    New-Item -ItemType Directory -Path (Join-Path $tempRoot "customers\pulmuone\issues\$missingReadmeName") | Out-Null
    Assert-CommandFails -Label 'issue status rejects missing README' -ExpectedMessagePattern 'Issue README missing' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $missingReadmeName -Status Closed -Reason 'Missing README test.' -Root $tempRoot
    }

    $duplicateName = '2026-07-04-duplicate-destination'
    $duplicateActivePath = Join-Path $tempRoot "customers\pulmuone\issues\$duplicateName"
    $duplicateClosedPath = Join-Path $tempRoot "customers\pulmuone\issues\closed\$duplicateName"
    New-Item -ItemType Directory -Path $duplicateActivePath | Out-Null
    New-Item -ItemType Directory -Path $duplicateClosedPath | Out-Null
    "# Duplicate destination`n`n- Status: Open`n" | Set-Content -LiteralPath (Join-Path $duplicateActivePath 'README.md') -Encoding UTF8 -NoNewline
    Assert-CommandFails -Label 'issue status rejects duplicate destination' -ExpectedMessagePattern 'destination already exists' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $duplicateName -Status Closed -Reason 'Duplicate destination test.' -Root $tempRoot
    }
    Assert-FileContains -Path (Join-Path $duplicateActivePath 'README.md') -ExpectedText @('- Status: Open') -Label 'Duplicate destination source README'

    $rollbackName = '2026-07-05-transition-rollback'
    $rollbackActivePath = Join-Path $tempRoot "customers\pulmuone\issues\$rollbackName"
    New-Item -ItemType Directory -Path $rollbackActivePath | Out-Null
    $rollbackReadmePath = Join-Path $rollbackActivePath 'README.md'
    $rollbackLockPath = Join-Path $rollbackActivePath 'locked.log'
    $rollbackReadme = "# Rollback transition`n`n- Status: Open`n"
    Set-Content -LiteralPath $rollbackReadmePath -Value $rollbackReadme -Encoding UTF8 -NoNewline
    Set-Content -LiteralPath $rollbackLockPath -Value 'lock move' -Encoding UTF8 -NoNewline
    $lockStream = [System.IO.File]::Open($rollbackLockPath, 'Open', 'ReadWrite', 'None')
    try {
        Assert-CommandFails -Label 'issue transition restores README after move failure' -Command {
            & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $rollbackName -Status Closed -Reason 'Rollback test.' -Root $tempRoot
        }
    }
    finally {
        $lockStream.Dispose()
    }
    if (-not (Test-Path -LiteralPath $rollbackActivePath -PathType Container)) { throw 'Failed transition did not retain the active issue.' }
    $restoredRollbackReadme = Get-Content -LiteralPath $rollbackReadmePath -Raw -Encoding UTF8
    if ($restoredRollbackReadme -ne $rollbackReadme) { throw 'Failed transition did not restore the original README.' }

    $writeThenThrowName = '2026-07-06-transition-write-then-throw'
    $writeThenThrowActivePath = Join-Path $tempRoot "customers\pulmuone\issues\$writeThenThrowName"
    $writeThenThrowDestinationPath = Join-Path $tempRoot "customers\pulmuone\issues\closed\$writeThenThrowName"
    $writeThenThrowReadmePath = Join-Path $writeThenThrowActivePath 'README.md'
    $writeThenThrowOriginalReadme = "# Write-then-throw rollback`r`n`r`n- Status: Open`r`n`r`nPreserve these exact bytes.`r`n"
    New-Item -ItemType Directory -Path $writeThenThrowActivePath | Out-Null
    Set-Content -LiteralPath $writeThenThrowReadmePath -Value $writeThenThrowOriginalReadme -Encoding UTF8 -NoNewline
    $writeThenThrowOriginalBytes = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($writeThenThrowReadmePath))

    function Set-Content {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [string]$LiteralPath,

            [Parameter(Mandatory)]
            [object]$Value,

            [string]$Encoding,

            [switch]$NoNewline
        )

        Microsoft.PowerShell.Management\Set-Content `
            -LiteralPath $LiteralPath `
            -Value $Value `
            -Encoding $Encoding `
            -NoNewline:$NoNewline
        if ($LiteralPath -eq $writeThenThrowReadmePath -and ([string]$Value) -match '(?m)^- Status: Closed\r?$') {
            throw 'Simulated transition README write failure after mutation.'
        }
    }

    try {
        Assert-CommandFails `
            -Label 'issue transition restores README after write mutates then throws' `
            -ExpectedMessagePattern 'Simulated transition README write failure after mutation' `
            -Command {
                & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') `
                    -Customer pulmuone `
                    -Issue $writeThenThrowName `
                    -Status Closed `
                    -Reason 'Write failure rollback test.' `
                    -Root $tempRoot
            }
    }
    finally {
        Remove-Item -LiteralPath Function:\Set-Content
    }

    if (-not (Test-Path -LiteralPath $writeThenThrowActivePath -PathType Container)) {
        throw 'Write-then-throw transition did not retain the active issue.'
    }
    if (Test-Path -LiteralPath $writeThenThrowDestinationPath) {
        throw 'Write-then-throw transition left an archive destination.'
    }
    $writeThenThrowReadmeAfterRollback = Get-Content -LiteralPath $writeThenThrowReadmePath -Raw -Encoding UTF8
    if ($writeThenThrowReadmeAfterRollback -cne $writeThenThrowOriginalReadme) {
        throw 'Write-then-throw transition did not restore the original README content.'
    }
    if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($writeThenThrowReadmePath)) -cne $writeThenThrowOriginalBytes) {
        throw 'Write-then-throw transition did not restore the original README bytes.'
    }

    $koreanIssueTempInputText = 'Korean slug intake.'
    Set-Content -Path $issueTempInputPath -Value $koreanIssueTempInputText -Encoding UTF8 -NoNewline
    $koreanIssueSummary = [string]::Concat([char]0xBA54, [char]0xC77C, ' ', [char]0xC624, [char]0xB958)
    $koreanIssueSlug = $koreanIssueSummary -replace '\s+', '-'
    & (Join-Path $tempRoot 'scripts\New-CustomerIssue.ps1') `
        -Customer pulmuone `
        -Summary $koreanIssueSummary `
        -RequestText 'Korean summary slug preservation.' `
        -Root $tempRoot `
        -Date '2026-06-30'

    $koreanIssuePath = Join-Path $tempRoot ('customers\pulmuone\issues\2026-06-30-' + $koreanIssueSlug)
    if (-not (Test-Path $koreanIssuePath)) {
        throw "Customer issue folder did not preserve Korean slug text: $koreanIssuePath"
    }

    if (@(Get-ChildItem -Path $issueTempPath -Force).Count -ne 0) {
        throw "Customer issue temp folder was not emptied after Korean issue creation: $issueTempPath"
    }

    $customerTasksPath = Join-Path $tempRoot 'customers\pulmuone\.vscode\tasks.json'
    Assert-CodexAutoTask -Path $customerTasksPath -Label 'Generated customer VS Code'

    $oldForegroundCodexTask = @'
{
  "version": "2.0.0",
  "tasks": [
    {
      "label": "Start Codex",
      "type": "shell",
      "command": "codex",
      "options": {
        "cwd": "${workspaceFolder}"
      },
      "problemMatcher": [],
      "presentation": {
        "reveal": "always",
        "focus": true,
        "panel": "dedicated",
        "clear": true
      },
      "runOptions": {
        "runOn": "folderOpen"
      }
    }
  ]
}
'@
    Set-Content -Path $customerTasksPath -Value $oldForegroundCodexTask -Encoding UTF8 -NoNewline
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
    Assert-CodexAutoTask -Path $customerTasksPath -Label 'Backfilled customer VS Code'

    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/README.md'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/.gitignore'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/.vscode/tasks.json'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/docs/notes/work.md'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/refs/reference.md'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/release/smoke-release/manifest.json'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/issues/_temp/input.log'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/issues/2026-06-30-sample-issue/README.md'

    $awcRepo = Join-Path $tempRoot 'customers\pulmuone\repo\awc'
    $awcBareRemote = Join-Path $tempRoot 'customers\pulmuone\git\awc.git'
    if (-not (Test-Path (Join-Path $awcBareRemote 'HEAD'))) {
        throw "Module bare remote was not generated: $awcBareRemote"
    }

    $isBareRemote = (git -C $awcBareRemote rev-parse --is-bare-repository).Trim()
    if ($isBareRemote -ne 'true') {
        throw "Module remote is not a bare Git repository: $awcBareRemote"
    }

    $bareRemoteHead = (git --git-dir="$awcBareRemote" symbolic-ref --short HEAD).Trim()
    if ($bareRemoteHead -ne 'main') {
        throw "Module bare remote HEAD should point to main, found $bareRemoteHead."
    }

    $originUrl = (git -C $awcRepo remote get-url origin).Trim()
    $expectedOriginUrl = [System.IO.Path]::GetFullPath($awcBareRemote).TrimEnd('\')
    $actualOriginUrl = [System.IO.Path]::GetFullPath($originUrl).TrimEnd('\')
    if (-not [string]::Equals($actualOriginUrl, $expectedOriginUrl, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Module origin mismatch. Expected $expectedOriginUrl, found $originUrl."
    }

    $localMainCommit = (git -C $awcRepo rev-parse main).Trim()
    $remoteMainCommit = (git --git-dir="$awcBareRemote" rev-parse main).Trim()
    if ($remoteMainCommit -ne $localMainCommit) {
        throw "Module bare remote main is not synchronized with local main."
    }

    Assert-GitIgnored -Root $awcRepo -RelativePath '.understand-anything/knowledge-graph.json'
    Assert-GitIgnored -Root $awcRepo -RelativePath 'src/.understand-anything/knowledge-graph.json'
    Assert-GitIgnored -Root $awcRepo -RelativePath 'docs/local-private/secret.txt'
    Assert-GitIgnored -Root $awcRepo -RelativePath '.env'

    $customerReadmePath = Join-Path $tempRoot 'customers\pulmuone\README.md'
    $customerAgentsPath = Join-Path $tempRoot 'customers\pulmuone\AGENTS.md'
    $customerGitignorePath = Join-Path $tempRoot 'customers\pulmuone\.gitignore'
    $customerTasksPath = Join-Path $tempRoot 'customers\pulmuone\.vscode\tasks.json'
    $customerIssueRequestTemplatePath = Join-Path $tempRoot 'customers\pulmuone\issues\_template\request.md'
    $customerIssueAnalysisTemplatePath = Join-Path $tempRoot 'customers\pulmuone\issues\_template\analysis.md'
    $bmideReadmePath = Join-Path $tempRoot 'customers\pulmuone\repo\bmide\README.md'
    $customCustomerReadmeBefore = 'Custom customer README before managed content must be preserved.'
    $customCustomerReadmeAfter = 'Custom customer README after managed content must be preserved.'
    $customCustomerAgentsBefore = 'Custom customer AGENTS before managed content must be preserved.'
    $customCustomerAgentsAfter = 'Custom customer AGENTS after managed content must be preserved.'
    $staleManagedIssueSection = @"
$managedIssueIntakeStartMarker
## Issue Intake

- Do not use status folders such as ``closed``.
$managedIssueIntakeEndMarker
"@
    $customCustomerReadme = $customCustomerReadmeBefore + [Environment]::NewLine + $staleManagedIssueSection + [Environment]::NewLine + $customCustomerReadmeAfter
    $customCustomerAgents = $customCustomerAgentsBefore + [Environment]::NewLine + $staleManagedIssueSection + [Environment]::NewLine + $customCustomerAgentsAfter
    $customCustomerGitignore = 'custom-generated-ignore-rule'
    $customCustomerTasks = '{"version":"2.0.0","tasks":[]}'
    $customIssueRequestTemplate = "# Customer-specific request template`n`nKeep this customized intake shape."
    $customReadme = 'Custom BMIDE README must be preserved.'

    Set-Content -Path $customerReadmePath -Value $customCustomerReadme -Encoding UTF8
    Set-Content -Path $customerAgentsPath -Value $customCustomerAgents -Encoding UTF8
    Set-Content -Path $customerGitignorePath -Value $customCustomerGitignore -Encoding UTF8
    Set-Content -Path $customerTasksPath -Value $customCustomerTasks -Encoding UTF8
    Set-Content -Path $customerIssueRequestTemplatePath -Value $customIssueRequestTemplate -Encoding UTF8
    Remove-Item -Path $customerIssueAnalysisTemplatePath
    Set-Content -Path $bmideReadmePath -Value $customReadme -Encoding UTF8
    $customerReadmeBeforeManagedSync = Get-Content -LiteralPath $customerReadmePath -Raw -Encoding UTF8
    $customerAgentsBeforeManagedSync = Get-Content -LiteralPath $customerAgentsPath -Raw -Encoding UTF8
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot

    $actualCustomerReadme = Assert-ManagedIssueIntakeSection `
        -Path $customerReadmePath `
        -ExpectedText $readmeIssueIntakeExpectedText `
        -Label 'Backfilled customer README managed issue intake section'
    $managedIssueSectionPattern = '(?s)^(?<Prefix>.*?)' + [regex]::Escape($managedIssueIntakeStartMarker) + '.*?' + [regex]::Escape($managedIssueIntakeEndMarker) + '(?<Suffix>.*)$'
    $expectedCustomerReadmeParts = [regex]::Match($customerReadmeBeforeManagedSync, $managedIssueSectionPattern)
    $actualCustomerReadmeParts = [regex]::Match($actualCustomerReadme, $managedIssueSectionPattern)
    if (-not $actualCustomerReadmeParts.Success -or
        $actualCustomerReadmeParts.Groups['Prefix'].Value -cne $expectedCustomerReadmeParts.Groups['Prefix'].Value -or
        $actualCustomerReadmeParts.Groups['Suffix'].Value -cne $expectedCustomerReadmeParts.Groups['Suffix'].Value) {
        throw "Existing customer README content outside the managed section was not preserved exactly: $customerReadmePath"
    }
    if ($actualCustomerReadme -match 'Do not use status folders') {
        throw "Existing customer README managed issue content was not synchronized: $customerReadmePath"
    }
    $actualCustomerReadmeBytes = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($customerReadmePath))

    $actualCustomerAgents = Assert-ManagedIssueIntakeSection `
        -Path $customerAgentsPath `
        -ExpectedText $agentsIssueIntakeExpectedText `
        -Label 'Backfilled customer AGENTS managed issue intake section'
    $expectedCustomerAgentsParts = [regex]::Match($customerAgentsBeforeManagedSync, $managedIssueSectionPattern)
    $actualCustomerAgentsParts = [regex]::Match($actualCustomerAgents, $managedIssueSectionPattern)
    if (-not $actualCustomerAgentsParts.Success -or
        $actualCustomerAgentsParts.Groups['Prefix'].Value -cne $expectedCustomerAgentsParts.Groups['Prefix'].Value -or
        $actualCustomerAgentsParts.Groups['Suffix'].Value -cne $expectedCustomerAgentsParts.Groups['Suffix'].Value) {
        throw "Existing customer AGENTS content outside the managed section was not preserved exactly: $customerAgentsPath"
    }
    if ($actualCustomerAgents -match 'Do not use status folders') {
        throw "Existing customer AGENTS managed issue content was not synchronized: $customerAgentsPath"
    }
    $actualCustomerAgentsBytes = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($customerAgentsPath))

    $legacyCompletedName = '2026-06-29-legacy-completed'
    $legacyCompletedPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyCompletedName"
    $legacyCompletedOriginalReadme = "# Legacy completed`n`n- Status: Completed`n`n## Resolution`n`nVerified.`n"
    New-Item -ItemType Directory -Path $legacyCompletedPath | Out-Null
    Set-Content -LiteralPath (Join-Path $legacyCompletedPath 'README.md') -Value $legacyCompletedOriginalReadme -Encoding UTF8 -NoNewline

    $legacyOpenName = '2026-06-29-legacy-open'
    $legacyOpenPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyOpenName"
    New-Item -ItemType Directory -Path $legacyOpenPath | Out-Null
    "# Legacy open`n`n- Status: Open`n" |
        Set-Content -LiteralPath (Join-Path $legacyOpenPath 'README.md') -Encoding UTF8 -NoNewline

    $legacyMissingStatusName = '2026-06-29-legacy-missing-status'
    $legacyMissingStatusPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyMissingStatusName"
    New-Item -ItemType Directory -Path $legacyMissingStatusPath | Out-Null
    "# Legacy missing status`n`nNo status metadata.`n" |
        Set-Content -LiteralPath (Join-Path $legacyMissingStatusPath 'README.md') -Encoding UTF8 -NoNewline

    $legacyOtherStatusName = '2026-06-29-legacy-other-status'
    $legacyOtherStatusPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyOtherStatusName"
    New-Item -ItemType Directory -Path $legacyOtherStatusPath | Out-Null
    "# Legacy other status`n`n- Status: Waiting`n" |
        Set-Content -LiteralPath (Join-Path $legacyOtherStatusPath 'README.md') -Encoding UTF8 -NoNewline

    $legacyCaseVariantName = '2026-06-29-legacy-case-variant'
    $legacyCaseVariantPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyCaseVariantName"
    New-Item -ItemType Directory -Path $legacyCaseVariantPath | Out-Null
    "# Legacy case variant`n`n- Status: completed`n" |
        Set-Content -LiteralPath (Join-Path $legacyCaseVariantPath 'README.md') -Encoding UTF8 -NoNewline

    $legacyMissingReadmeName = '2026-06-29-legacy-missing-readme'
    $legacyMissingReadmePath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyMissingReadmeName"
    New-Item -ItemType Directory -Path $legacyMissingReadmePath | Out-Null

    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot

    $migratedCompletedPath = Join-Path $tempRoot "customers\pulmuone\issues\closed\$legacyCompletedName"
    if (Test-Path -LiteralPath $legacyCompletedPath) { throw 'Legacy completed issue remained active.' }
    Assert-FileContains `
        -Path (Join-Path $migratedCompletedPath 'README.md') `
        -ExpectedText @('- Status: Closed', '## Resolution', 'Verified.') `
        -Label 'Migrated legacy issue README'
    $migratedReadme = Get-Content -LiteralPath (Join-Path $migratedCompletedPath 'README.md') -Raw -Encoding UTF8
    $expectedMigratedReadme = $legacyCompletedOriginalReadme.Replace('- Status: Completed', '- Status: Closed')
    if ($migratedReadme -cne $expectedMigratedReadme) {
        throw 'Legacy completed migration changed README content beyond the exact status line.'
    }
    if ($migratedReadme -match '(?m)^- Status:\s*Completed\s*$') {
        throw 'Legacy completed migration retained the Completed status.'
    }
    if ($migratedReadme -match '(?m)^- (Processed|Reason):') {
        throw 'Legacy completed migration invented processing metadata.'
    }

    foreach ($untouchedPath in @($legacyOpenPath, $legacyMissingStatusPath, $legacyOtherStatusPath, $legacyCaseVariantPath, $legacyMissingReadmePath)) {
        if (-not (Test-Path -LiteralPath $untouchedPath -PathType Container)) {
            throw "Legacy migration moved an issue without Completed status: $untouchedPath"
        }
    }
    Assert-FileContains -Path (Join-Path $legacyOpenPath 'README.md') -ExpectedText @('- Status: Open') -Label 'Legacy open README'
    Assert-FileContains -Path (Join-Path $legacyOtherStatusPath 'README.md') -ExpectedText @('- Status: Waiting') -Label 'Legacy other-status README'
    Assert-FileContains -Path (Join-Path $legacyCaseVariantPath 'README.md') -ExpectedText @('- Status: completed') -Label 'Legacy case-variant README'

    $writeFailureName = '2026-06-29-legacy-write-failure'
    $writeFailurePath = Join-Path $tempRoot "customers\pulmuone\issues\$writeFailureName"
    $writeFailureReadmePath = Join-Path $writeFailurePath 'README.md'
    $writeFailureOriginalReadme = "# Legacy write failure`n`n- Status: Completed`n`nPreserve this content.`n"
    New-Item -ItemType Directory -Path $writeFailurePath | Out-Null
    Set-Content -LiteralPath $writeFailureReadmePath -Value $writeFailureOriginalReadme -Encoding UTF8 -NoNewline

    function Set-Content {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [string]$LiteralPath,

            [Parameter(Mandatory)]
            [object]$Value,

            [string]$Encoding,

            [switch]$NoNewline
        )

        Microsoft.PowerShell.Management\Set-Content `
            -LiteralPath $LiteralPath `
            -Value $Value `
            -Encoding $Encoding `
            -NoNewline:$NoNewline
        if ($LiteralPath -eq $writeFailureReadmePath -and ([string]$Value) -match '(?m)^- Status: Closed\r?$') {
            throw 'Simulated README write failure.'
        }
    }

    try {
        Assert-CommandFails -Label 'legacy migration rolls back README write failure' -ExpectedMessagePattern 'Simulated README write failure' -Command {
            & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
        }
    }
    finally {
        Remove-Item -LiteralPath Function:\Set-Content
    }

    $writeFailureReadmeAfterRollback = Get-Content -LiteralPath $writeFailureReadmePath -Raw -Encoding UTF8
    if ($writeFailureReadmeAfterRollback -ne $writeFailureOriginalReadme) {
        throw 'Legacy migration did not restore the original README after a write failure.'
    }
    if (-not (Test-Path -LiteralPath $writeFailurePath -PathType Container)) {
        throw 'Legacy migration moved the issue after a README write failure.'
    }
    Remove-Item -LiteralPath $writeFailurePath -Recurse

    $moveFailureName = '2026-06-29-legacy-move-failure'
    $moveFailurePath = Join-Path $tempRoot "customers\pulmuone\issues\$moveFailureName"
    $moveFailureReadmePath = Join-Path $moveFailurePath 'README.md'
    $moveFailureOriginalReadme = "# Legacy move failure`n`n- Status: Completed`n`nPreserve this content too.`n"
    New-Item -ItemType Directory -Path $moveFailurePath | Out-Null
    Set-Content -LiteralPath $moveFailureReadmePath -Value $moveFailureOriginalReadme -Encoding UTF8 -NoNewline

    function Move-Item {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [string]$LiteralPath,

            [Parameter(Mandatory)]
            [string]$Destination
        )

        Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination -ErrorAction Stop
        if ($LiteralPath -eq $moveFailurePath) {
            throw 'Simulated post-move failure.'
        }
    }

    try {
        Assert-CommandFails -Label 'legacy migration rolls back post-move failure' -ExpectedMessagePattern 'Simulated post-move failure' -Command {
            & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
        }
    }
    finally {
        Remove-Item -LiteralPath Function:\Move-Item
    }

    $moveFailureDestinationPath = Join-Path $tempRoot "customers\pulmuone\issues\closed\$moveFailureName"
    if (-not (Test-Path -LiteralPath $moveFailurePath -PathType Container)) {
        throw 'Legacy migration did not restore the issue directory after a post-move failure.'
    }
    if (Test-Path -LiteralPath $moveFailureDestinationPath) {
        throw 'Legacy migration left an archive destination after a post-move failure.'
    }
    $moveFailureReadmeAfterRollback = Get-Content -LiteralPath $moveFailureReadmePath -Raw -Encoding UTF8
    if ($moveFailureReadmeAfterRollback -ne $moveFailureOriginalReadme) {
        throw 'Legacy migration did not restore the original README after a post-move failure.'
    }
    Remove-Item -LiteralPath $moveFailurePath -Recurse

    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
    if (-not (Test-Path -LiteralPath $migratedCompletedPath -PathType Container)) {
        throw 'Second workspace generation changed the migrated issue.'
    }
    $migratedReadmeAfterSecondRun = Get-Content -LiteralPath (Join-Path $migratedCompletedPath 'README.md') -Raw -Encoding UTF8
    if ($migratedReadmeAfterSecondRun -ne $migratedReadme) {
        throw 'Second workspace generation changed the migrated issue README.'
    }

    $readmeAfterSecondBackfill = Assert-ManagedIssueIntakeSection `
        -Path $customerReadmePath `
        -ExpectedText $readmeIssueIntakeExpectedText `
        -Label 'Idempotent customer README managed issue intake section'
    if ($readmeAfterSecondBackfill -ne $actualCustomerReadme) {
        throw "Customer README managed issue intake section was duplicated or changed unexpectedly: $customerReadmePath"
    }
    if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($customerReadmePath)) -cne $actualCustomerReadmeBytes) {
        throw "Second workspace generation changed customer README bytes: $customerReadmePath"
    }

    $agentsAfterSecondBackfill = Assert-ManagedIssueIntakeSection `
        -Path $customerAgentsPath `
        -ExpectedText $agentsIssueIntakeExpectedText `
        -Label 'Idempotent customer AGENTS managed issue intake section'
    if ($agentsAfterSecondBackfill -ne $actualCustomerAgents) {
        throw "Customer AGENTS managed issue intake section was duplicated or changed unexpectedly: $customerAgentsPath"
    }
    if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($customerAgentsPath)) -cne $actualCustomerAgentsBytes) {
        throw "Second workspace generation changed customer AGENTS bytes: $customerAgentsPath"
    }

    $actualCustomerGitignore = (Get-Content -Path $customerGitignorePath -Raw -Encoding UTF8).Trim()
    if ($actualCustomerGitignore -ne $customCustomerGitignore) {
        throw "Existing customer .gitignore was overwritten unexpectedly: $customerGitignorePath"
    }

    $actualCustomerTasks = (Get-Content -Path $customerTasksPath -Raw -Encoding UTF8).Trim()
    if ($actualCustomerTasks -ne $customCustomerTasks) {
        throw "Existing customer VS Code tasks.json was overwritten unexpectedly: $customerTasksPath"
    }

    $actualIssueRequestTemplate = (Get-Content -Path $customerIssueRequestTemplatePath -Raw -Encoding UTF8).Trim()
    if ($actualIssueRequestTemplate -ne $customIssueRequestTemplate) {
        throw "Existing customer issue request template was overwritten unexpectedly: $customerIssueRequestTemplatePath"
    }

    Assert-FileContains `
        -Path $customerIssueAnalysisTemplatePath `
        -ExpectedText $issueTemplateExpectations['analysis.md'] `
        -Label 'Backfilled customer issue analysis template'

    $actualReadme = (Get-Content -Path $bmideReadmePath -Raw -Encoding UTF8).Trim()
    if ($actualReadme -ne $customReadme) {
        throw "Existing module README was overwritten unexpectedly: $bmideReadmePath"
    }

    $fakeCodeBin = Join-Path $tempRoot 'fake-code-bin'
    New-Item -ItemType Directory -Path $fakeCodeBin -Force | Out-Null
    $fakeCodeOutput = Join-Path $tempRoot 'fake-code-output.txt'
    Set-Content -Path (Join-Path $fakeCodeBin 'Code.exe') -Value 'This fake Code.exe should not be invoked by Open-CustomerWorkspace.ps1.' -Encoding ASCII
    Set-Content -Path (Join-Path $fakeCodeBin 'code.cmd') -Value '@echo off
echo %*>"%DXT_FAKE_CODE_OUTPUT%"
' -Encoding ASCII
    $env:DXT_FAKE_CODE_OUTPUT = $fakeCodeOutput
    $env:PATH = $fakeCodeBin + [System.IO.Path]::PathSeparator + $originalPath

    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tempRoot 'scripts\Open-CustomerWorkspace.ps1') -Customer pulmuone
    if ($LASTEXITCODE -ne 0) {
        throw "Open-CustomerWorkspace.ps1 failed when invoked via powershell -File."
    }

    $openedWorkspace = (Get-Content -Path $fakeCodeOutput -Raw -Encoding UTF8).Trim()
    $expectedWorkspace = Join-Path $tempRoot 'customers\pulmuone'
    if (-not [string]::Equals($openedWorkspace, $expectedWorkspace, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Open-CustomerWorkspace.ps1 opened '$openedWorkspace', expected '$expectedWorkspace'."
    }

    $baseTag = 'smoke-base'

    git -C $awcRepo checkout -b work/smoke | Out-Null

    $baselinePath = Join-Path $awcRepo 'baseline.txt'
    Set-Content -Path $baselinePath -Value 'smoke baseline file' -Encoding UTF8
    Set-Content -Path (Join-Path $awcRepo 'delete-me.txt') -Value 'will be removed for smoke test' -Encoding UTF8
    Set-Content -Path (Join-Path $awcRepo 'old-name.txt') -Value 'will be renamed for smoke test' -Encoding UTF8
    git -C $awcRepo add baseline.txt delete-me.txt old-name.txt | Out-Null
    git -C $awcRepo commit -m 'test: add baseline file' | Out-Null

    git -C $awcRepo tag $baseTag | Out-Null

    $failedReleaseName = 'smoke-failed-release'
    $failedReleasePath = Join-Path $tempRoot "customers\pulmuone\release\$failedReleaseName"
    $badRefFailed = $false
    try {
        & (Join-Path $tempRoot 'scripts\Export-ReleasePackage.ps1') `
            -Customer pulmuone `
            -ReleaseName $failedReleaseName `
            -BaseRef $baseTag `
            -TargetRef 'missing-ref-for-smoke-test' `
            -Modules awc `
            -Root $tempRoot
    }
    catch {
        $badRefFailed = $true
    }

    if (-not $badRefFailed) {
        throw 'Release export with a missing target ref succeeded unexpectedly.'
    }

    if (Test-Path $failedReleasePath) {
        throw "Failed release export left a partial release directory: $failedReleasePath"
    }

    Set-Content -Path (Join-Path $awcRepo 'smoke.txt') -Value 'smoke release file' -Encoding UTF8
    git -C $awcRepo rm delete-me.txt | Out-Null
    git -C $awcRepo mv old-name.txt renamed.txt | Out-Null
    git -C $awcRepo add -A | Out-Null
    git -C $awcRepo commit -m 'test: add smoke release file' | Out-Null
    $targetTag = 'smoke-target'
    git -C $awcRepo tag $targetTag | Out-Null
    git -C $awcRepo checkout $baseTag | Out-Null

    & (Join-Path $tempRoot 'scripts\Export-ReleasePackage.ps1') `
        -Customer pulmuone `
        -ReleaseName 'smoke-release' `
        -BaseRef $baseTag `
        -TargetRef $targetTag `
        -Modules awc `
        -TaskId 'TASK-SMOKE-001' `
        -RequestedBy 'DXT Smoke Test' `
        -Root $tempRoot

    $manifestPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\manifest.json'
    $releaseFilePath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\smoke.txt'
    $renamedReleaseFilePath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\renamed.txt'
    $oldRenameSourcePath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\old-name.txt'
    $changedFilesPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\changed-files.txt'
    $deletedFilesPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\deleted-files.txt'
    $knowledgeBasePath = Join-Path $tempRoot 'siemens\knowledge_base\teamcenter-overview.md'
    $releaseNotesPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\release-notes.md'
    $validationChecklistPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\validation-checklist.md'

    if (-not (Test-Path $manifestPath)) {
        throw "manifest.json was not generated: $manifestPath"
    }

    $manifest = Get-Content -Path $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not (Test-Path $changedFilesPath)) {
        throw "Changed files list was not generated: $changedFilesPath"
    }

    if (-not (Test-Path $deletedFilesPath)) {
        throw "Deleted files list was not generated: $deletedFilesPath"
    }

    $changedFilesText = Get-Content -Path $changedFilesPath -Raw -Encoding UTF8
    $deletedFilesText = Get-Content -Path $deletedFilesPath -Raw -Encoding UTF8

    if ($manifest.modules.Count -ne 1) {
        throw "Expected one module entry in manifest, found $($manifest.modules.Count)."
    }

    $moduleManifest = $manifest.modules[0]
    if ($moduleManifest.name -ne 'awc') {
        throw "Expected module manifest name 'awc', found '$($moduleManifest.name)'."
    }

    if ($moduleManifest.changedCount -ne 2) {
        throw "Expected manifest changedCount of 2, found $($moduleManifest.changedCount)."
    }

    if ($moduleManifest.deletedCount -ne 2) {
        throw "Expected manifest deletedCount of 2, found $($moduleManifest.deletedCount)."
    }

    $expectedChanged = @('smoke.txt', 'renamed.txt')
    foreach ($expected in $expectedChanged) {
        if (-not ($moduleManifest.changedFiles -contains $expected)) {
            throw "Expected changed file '$expected' not present in manifest."
        }
    }

    foreach ($expected in $expectedChanged) {
        if ($changedFilesText -notmatch [regex]::Escape($expected)) {
            throw "Expected changed file '$expected' not present in changed-files.txt."
        }
    }

    $expectedDeleted = @('delete-me.txt', 'old-name.txt')
    foreach ($expected in $expectedDeleted) {
        if (-not ($moduleManifest.deletedFiles -contains $expected)) {
            throw "Expected deleted file '$expected' not present in manifest."
        }
    }

    foreach ($expected in $expectedDeleted) {
        if ($deletedFilesText -notmatch [regex]::Escape($expected)) {
            throw "Expected deleted file '$expected' not present in deleted-files.txt."
        }
    }

    if (-not (Test-Path $releaseFilePath)) {
        throw "Release output file was not generated: $releaseFilePath"
    }

    $releaseFileText = (Get-Content -Path $releaseFilePath -Raw -Encoding UTF8).Trim()
    if ($releaseFileText -ne 'smoke release file') {
        throw "Release output file content does not match TargetRef: $releaseFilePath"
    }

    if (-not (Test-Path $renamedReleaseFilePath)) {
        throw "Renamed release output file was not generated: $renamedReleaseFilePath"
    }

    if (Test-Path $oldRenameSourcePath) {
        throw "Old rename source file was unexpectedly included: $oldRenameSourcePath"
    }

    if (-not (Test-Path $releaseNotesPath)) {
        throw "Release notes missing: $releaseNotesPath"
    }

    if (-not (Test-Path $validationChecklistPath)) {
        throw "Validation checklist missing: $validationChecklistPath"
    }

    $validationChecklistText = Get-Content -Path $validationChecklistPath -Raw -Encoding UTF8
    foreach ($expectedSection in @('Reproduction conditions', 'Impact scope', 'Test procedure', 'Rollback procedure')) {
        if ($validationChecklistText -notmatch [regex]::Escape($expectedSection)) {
            throw "Validation checklist missing section: $expectedSection"
        }
    }

    if ($manifest.evidence.taskId -ne 'TASK-SMOKE-001') {
        throw "Manifest evidence taskId mismatch: $($manifest.evidence.taskId)"
    }

    if ($manifest.evidence.requestedBy -ne 'DXT Smoke Test') {
        throw "Manifest evidence requestedBy mismatch: $($manifest.evidence.requestedBy)"
    }

    if ($manifest.evidence.policyLevel -ne 'L3') {
        throw "Manifest evidence policyLevel mismatch: $($manifest.evidence.policyLevel)"
    }

    if ($manifest.evidence.validationStatus -ne 'pending') {
        throw "Manifest evidence validationStatus mismatch: $($manifest.evidence.validationStatus)"
    }

    $baseCommit = (git -C $awcRepo rev-parse $baseTag).Trim()
    $targetCommit = (git -C $awcRepo rev-parse $targetTag).Trim()
    if ($moduleManifest.baseCommit -ne $baseCommit) {
        throw "Manifest baseCommit mismatch. Expected $baseCommit, found $($moduleManifest.baseCommit)."
    }

    if ($moduleManifest.targetCommit -ne $targetCommit) {
        throw "Manifest targetCommit mismatch. Expected $targetCommit, found $($moduleManifest.targetCommit)."
    }

    if (-not (Test-Path $knowledgeBasePath)) {
        throw "Siemens knowledge base file missing: $knowledgeBasePath"
    }

    Write-Host "Smoke test passed: $tempRoot"
}
finally {
    $env:GIT_AUTHOR_NAME = $originalAuthorName
    $env:GIT_AUTHOR_EMAIL = $originalAuthorEmail
    $env:GIT_COMMITTER_NAME = $originalCommitterName
    $env:GIT_COMMITTER_EMAIL = $originalCommitterEmail
    $env:PATH = $originalPath
    $env:DXT_FAKE_CODE_OUTPUT = $originalFakeCodeOutput
    Write-Host "Smoke test root retained for inspection: $tempRoot"
}
