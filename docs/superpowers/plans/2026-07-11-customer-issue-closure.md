# Customer Issue Closure Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Archive completed and canceled customer issues under `closed` and `canceled`, record disposition metadata, and automatically migrate legacy `Completed` issues.

**Architecture:** A new `Set-CustomerIssueStatus.ps1` command owns individual `Open -> Closed|Canceled` transitions and rollback. The workspace generator owns idempotent archive-folder creation plus legacy migration, while the issue generator checks names across active and archived locations. Managed documentation is synchronized so existing customer workspaces receive the new lifecycle rules without losing custom content.

**Tech Stack:** PowerShell 5.1-compatible scripts, Markdown templates, the existing `scripts/Test-WorkflowAutomation.ps1` smoke-test harness, Git.

## Global Constraints

- Active issues remain direct children of `customers/<customer>/issues`.
- Archive directories are exactly `closed` and `canceled`; do not add `open` or `waiting`.
- Supported transitions are only `Open -> Closed` and `Open -> Canceled`.
- Newly processed issues require a single-line reason and receive a `yyyy-MM-dd` processing date.
- Legacy `Status: Completed` migration changes only the status to `Closed`; it must not invent `Processed` or `Reason` values.
- No reopen or archive-to-archive transition is supported.
- The worktree already contains user-owned edits in several target files. Before every commit, inspect the staged diff and stage only this plan's hunks; never discard or silently include unrelated edits.
- Use `Set-Content -Encoding UTF8 -NoNewline` consistently with the existing issue scripts.

---

## File Structure

- Create `scripts/Set-CustomerIssueStatus.ps1`: validate and perform one issue transition with rollback.
- Modify `scripts/New-CustomerIssue.ps1`: reserve names across active, closed, and canceled locations.
- Modify `scripts/New-CustomerWorkspace.ps1`: create archive folders, migrate legacy completed issues, and synchronize managed lifecycle documentation.
- Modify `scripts/Test-WorkflowAutomation.ps1`: exercise status transitions, failures, migration, uniqueness, and idempotency.
- Modify `templates/customer/README.md`: explain active and archived issue layout.
- Modify `templates/customer/AGENTS.md`: instruct Codex how to invoke close/cancel transitions.
- Modify `README.md`: document the repository-level issue lifecycle.

### Task 1: Individual Closed and Canceled Transitions

**Files:**
- Create: `scripts/Set-CustomerIssueStatus.ps1`
- Modify: `scripts/Test-WorkflowAutomation.ps1:471-607`

**Interfaces:**
- Consumes: `config/customers.json` customer entries and an active issue directory with `README.md` containing `- Status: Open`.
- Produces: `Set-CustomerIssueStatus.ps1 -Customer <code> -Issue <name> -Status <Closed|Canceled> -Reason <text> [-Date yyyy-MM-dd] [-Root <path>]`.

- [ ] **Step 1: Add failing transition and validation tests**

After the first issue assertions in `scripts/Test-WorkflowAutomation.ps1`, add this exact smoke-test block. It uses the existing first issue for close coverage and creates a small second fixture for cancel coverage.

```powershell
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

    $invalidIssueName = '2026-07-02-invalid-transition'
    $invalidIssuePath = Join-Path $tempRoot "customers\pulmuone\issues\$invalidIssueName"
    New-Item -ItemType Directory -Path $invalidIssuePath | Out-Null
    "# Invalid transition`n`n- Status: Open`n" | Set-Content -LiteralPath (Join-Path $invalidIssuePath 'README.md') -Encoding UTF8 -NoNewline

    Assert-CommandFails -Label 'issue status rejects empty reason' -ExpectedMessagePattern 'Reason is required' -Command {
        & (Join-Path $tempRoot 'scripts\Set-CustomerIssueStatus.ps1') -Customer pulmuone -Issue $invalidIssueName -Status Closed -Reason ' ' -Root $tempRoot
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
```

- [ ] **Step 2: Run the smoke test and verify RED**

Run:

```powershell
.\scripts\Test-WorkflowAutomation.ps1
```

Expected: FAIL when PowerShell cannot find `scripts/Set-CustomerIssueStatus.ps1`. Confirm the failure occurs after the existing issue creation assertions.

- [ ] **Step 3: Implement the minimal status command**

Create `scripts/Set-CustomerIssueStatus.ps1` with the following complete implementation:

```powershell
param(
    [Parameter(Mandatory)]
    [string]$Customer,

    [Parameter(Mandatory)]
    [string]$Issue,

    [Parameter(Mandatory)]
    [string]$Status,

    [Parameter(Mandatory)]
    [string]$Reason,

    [string]$Date = (Get-Date -Format 'yyyy-MM-dd'),
    [string]$Root = (Resolve-Path (Join-Path (& { if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path } }) '..')).Path
)

$ErrorActionPreference = 'Stop'

function Assert-SafePathSegment {
    param(
        [Parameter(Mandatory)][string]$Value,
        [Parameter(Mandatory)][string]$FieldName,
        [switch]$AsciiOnly
    )

    if ([string]::IsNullOrWhiteSpace($Value)) { throw "$FieldName is required." }
    if ([System.IO.Path]::IsPathRooted($Value) -or $Value -match '[\\/]' -or $Value -match '\.\.') {
        throw "$FieldName must be a safe path segment: $Value"
    }
    if ($Value -eq '.' -or $Value.EndsWith('.') -or $Value.EndsWith(' ')) {
        throw "$FieldName must be a safe path segment: $Value"
    }
    if ($Value -match '^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$') {
        throw "$FieldName must be a safe path segment: $Value"
    }
    if ($AsciiOnly -and $Value -notmatch '^[A-Za-z0-9._-]+$') {
        throw "$FieldName contains unsupported characters: $Value"
    }
    if (-not $AsciiOnly) {
        foreach ($invalidCharacter in [System.IO.Path]::GetInvalidFileNameChars()) {
            if ($Value.Contains([string]$invalidCharacter)) {
                throw "$FieldName contains unsupported characters: $Value"
            }
        }
    }
}

if ($Status -notin @('Closed', 'Canceled')) {
    throw "Status must be Closed or Canceled: $Status"
}
if ([string]::IsNullOrWhiteSpace($Reason)) { throw 'Reason is required.' }
if ($Reason -match '[\r\n]') { throw 'Reason must be a single line.' }

$parsedDate = [datetime]::MinValue
if ($Date -notmatch '^\d{4}-\d{2}-\d{2}$' -or
    -not [datetime]::TryParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsedDate)) {
    throw "Date must use yyyy-MM-dd format: $Date"
}

$reservedIssueNames = @('_temp', '_template', 'closed', 'canceled')
if ($Issue -in $reservedIssueNames) { throw "Cannot process reserved issue name: $Issue" }
Assert-SafePathSegment -Value $Issue -FieldName 'Issue name'

$configPath = Join-Path $Root 'config/customers.json'
if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { throw "Missing config file: $configPath" }
$config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$customerEntry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $customerEntry) { throw "Unknown customer: $Customer" }
Assert-SafePathSegment -Value $customerEntry.code -FieldName 'Customer code' -AsciiOnly

$issuesPath = Join-Path (Join-Path (Join-Path $Root 'customers') $customerEntry.code) 'issues'
$sourcePath = Join-Path $issuesPath $Issue
if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) { throw "Active issue not found: $sourcePath" }

$archiveName = if ($Status -eq 'Closed') { 'closed' } else { 'canceled' }
$archivePath = Join-Path $issuesPath $archiveName
if (-not (Test-Path -LiteralPath $archivePath -PathType Container)) {
    New-Item -ItemType Directory -Path $archivePath -Force | Out-Null
}
$destinationPath = Join-Path $archivePath $Issue
if (Test-Path -LiteralPath $destinationPath) { throw "Archive destination already exists: $destinationPath" }

$readmePath = Join-Path $sourcePath 'README.md'
if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) { throw "Issue README missing: $readmePath" }
$originalReadme = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
if ($originalReadme -notmatch '(?m)^- Status:\s*Open\s*$') {
    throw "Active issue status must be Open: $readmePath"
}

$newline = if ($originalReadme.Contains("`r`n")) { "`r`n" } else { "`n" }
$metadata = "- Status: $Status${newline}- Processed: $Date${newline}- Reason: $($Reason.Trim())"
$updatedReadme = [regex]::Replace($originalReadme, '(?m)^- (Processed|Reason):[^\r\n]*(\r?\n)?', '')
$updatedReadme = [regex]::Replace(
    $updatedReadme,
    '(?m)^- Status:\s*Open\s*$',
    [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $metadata },
    1
)

$readmeUpdated = $false
try {
    Set-Content -LiteralPath $readmePath -Value $updatedReadme -Encoding UTF8 -NoNewline
    $readmeUpdated = $true
    Move-Item -LiteralPath $sourcePath -Destination $destinationPath -ErrorAction Stop
    Write-Output ("Issue {0}: {1}" -f $Status.ToLowerInvariant(), $destinationPath)
}
catch {
    $originalError = $_
    $rollbackErrors = New-Object System.Collections.Generic.List[string]

    if ((Test-Path -LiteralPath $destinationPath -PathType Container) -and -not (Test-Path -LiteralPath $sourcePath)) {
        try { Move-Item -LiteralPath $destinationPath -Destination $sourcePath -ErrorAction Stop }
        catch { [void]$rollbackErrors.Add("Failed to restore issue directory: $($_.Exception.Message)") }
    }

    if ($readmeUpdated -and (Test-Path -LiteralPath $sourcePath -PathType Container)) {
        try { Set-Content -LiteralPath (Join-Path $sourcePath 'README.md') -Value $originalReadme -Encoding UTF8 -NoNewline }
        catch { [void]$rollbackErrors.Add("Failed to restore issue README: $($_.Exception.Message)") }
    }

    if ($rollbackErrors.Count -gt 0) {
        throw "Issue transition failed and rollback was incomplete. Original error: $($originalError.Exception.Message)$([Environment]::NewLine)$([string]::Join([Environment]::NewLine, $rollbackErrors))"
    }
    throw $originalError
}
```

- [ ] **Step 4: Run tests and verify GREEN**

Run:

```powershell
.\scripts\Test-WorkflowAutomation.ps1
```

Expected: PASS through the close, cancel, and validation assertions. If the later legacy status-folder assertion fails, leave that expected failure for Task 2.

- [ ] **Step 5: Commit only Task 1 changes**

Because `scripts/Test-WorkflowAutomation.ps1` already had user-owned edits before this task, stage only the new transition-test hunk:

```powershell
git add -- scripts/Set-CustomerIssueStatus.ps1
git add -p -- scripts/Test-WorkflowAutomation.ps1
git diff --cached --check
git diff --cached -- scripts/Set-CustomerIssueStatus.ps1 scripts/Test-WorkflowAutomation.ps1
git commit -m "feat: add customer issue status transitions"
```

Expected staged diff: the new status script plus only the transition-test block; no pre-existing smoke-test changes.

### Task 2: Archive Folders and Legacy Completed Migration

**Files:**
- Modify: `scripts/New-CustomerWorkspace.ps1:39-76,234-287`
- Modify: `scripts/Test-WorkflowAutomation.ps1:427-452,684-770`

**Interfaces:**
- Consumes: direct issue folders with `README.md` and the exact metadata line `- Status: Completed`.
- Produces: idempotent `issues/closed` and `issues/canceled` directories; legacy completed issues under `closed` with `Status: Closed` only.

- [ ] **Step 1: Add failing workspace and migration tests**

Replace the old assertion that forbids `closed` and add migration fixtures immediately before a workspace regeneration:

```powershell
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

    $legacyCompletedName = '2026-06-29-legacy-completed'
    $legacyCompletedPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyCompletedName"
    New-Item -ItemType Directory -Path $legacyCompletedPath | Out-Null
    "# Legacy completed`n`n- Status: Completed`n`n## Resolution`n`nVerified.`n" |
        Set-Content -LiteralPath (Join-Path $legacyCompletedPath 'README.md') -Encoding UTF8 -NoNewline

    $legacyOpenName = '2026-06-29-legacy-open'
    $legacyOpenPath = Join-Path $tempRoot "customers\pulmuone\issues\$legacyOpenName"
    New-Item -ItemType Directory -Path $legacyOpenPath | Out-Null
    "# Legacy open`n`n- Status: Open`n" |
        Set-Content -LiteralPath (Join-Path $legacyOpenPath 'README.md') -Encoding UTF8 -NoNewline

    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot

    $migratedCompletedPath = Join-Path $tempRoot "customers\pulmuone\issues\closed\$legacyCompletedName"
    if (Test-Path -LiteralPath $legacyCompletedPath) { throw 'Legacy completed issue remained active.' }
    Assert-FileContains -Path (Join-Path $migratedCompletedPath 'README.md') -ExpectedText @('- Status: Closed') -Label 'Migrated legacy issue README'
    $migratedReadme = Get-Content -LiteralPath (Join-Path $migratedCompletedPath 'README.md') -Raw -Encoding UTF8
    if ($migratedReadme -match '(?m)^- (Processed|Reason):') {
        throw 'Legacy completed migration invented processing metadata.'
    }
    if (-not (Test-Path -LiteralPath $legacyOpenPath -PathType Container)) {
        throw 'Legacy migration moved an open issue.'
    }

    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot
    if (-not (Test-Path -LiteralPath $migratedCompletedPath -PathType Container)) {
        throw 'Second workspace generation changed the migrated issue.'
    }
```

- [ ] **Step 2: Run the smoke test and verify RED**

Run `./scripts/Test-WorkflowAutomation.ps1`.

Expected: FAIL because `closed` and `canceled` are not generated, or because a `Completed` fixture remains active.

- [ ] **Step 3: Implement archive creation and migration**

Add this helper near the other helper functions in `New-CustomerWorkspace.ps1`:

```powershell
function Move-LegacyCompletedIssues {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$IssuesPath)

    $closedPath = Join-Path $IssuesPath 'closed'
    $reserved = @('_temp', '_template', 'closed', 'canceled')
    foreach ($issueDirectory in @(Get-ChildItem -LiteralPath $IssuesPath -Directory -Force)) {
        if ($issueDirectory.Name -in $reserved) { continue }

        $readmePath = Join-Path $issueDirectory.FullName 'README.md'
        if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) { continue }
        $originalReadme = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
        if ($originalReadme -notmatch '(?m)^- Status:\s*Completed\s*$') { continue }

        $destinationPath = Join-Path $closedPath $issueDirectory.Name
        if (Test-Path -LiteralPath $destinationPath) {
            throw "Legacy issue archive destination already exists: $destinationPath"
        }

        $updatedReadme = [regex]::Replace($originalReadme, '(?m)^- Status:\s*Completed\s*$', '- Status: Closed', 1)
        try {
            Set-Content -LiteralPath $readmePath -Value $updatedReadme -Encoding UTF8 -NoNewline
            Move-Item -LiteralPath $issueDirectory.FullName -Destination $destinationPath -ErrorAction Stop
        }
        catch {
            $originalError = $_
            if ((Test-Path -LiteralPath $destinationPath -PathType Container) -and -not (Test-Path -LiteralPath $issueDirectory.FullName)) {
                Move-Item -LiteralPath $destinationPath -Destination $issueDirectory.FullName -ErrorAction Stop
            }
            $restoredReadmePath = Join-Path $issueDirectory.FullName 'README.md'
            if (Test-Path -LiteralPath $restoredReadmePath -PathType Leaf) {
                Set-Content -LiteralPath $restoredReadmePath -Value $originalReadme -Encoding UTF8 -NoNewline
            }
            throw $originalError
        }
    }
}
```

Add archive folders to `$requiredDirs`:

```powershell
    (Join-Path $customerRoot 'issues/closed'),
    (Join-Path $customerRoot 'issues/canceled'),
```

Immediately after the `$requiredDirs` creation loop, invoke migration:

```powershell
$issuesPath = Join-Path $customerRoot 'issues'
Move-LegacyCompletedIssues -IssuesPath $issuesPath
```

- [ ] **Step 4: Run tests and verify GREEN**

Run:

```powershell
.\scripts\Test-WorkflowAutomation.ps1
```

Expected: archive folder and migration assertions PASS, including the second idempotency run.

- [ ] **Step 5: Commit only Task 2 changes**

```powershell
git add -p -- scripts/New-CustomerWorkspace.ps1 scripts/Test-WorkflowAutomation.ps1
git diff --cached --check
git diff --cached -- scripts/New-CustomerWorkspace.ps1 scripts/Test-WorkflowAutomation.ps1
git commit -m "feat: migrate completed customer issues"
```

Expected staged diff: archive creation, legacy migration, and their focused tests only.

### Task 3: Unique Names Across Active and Archived Issues

**Files:**
- Modify: `scripts/New-CustomerIssue.ps1:68-107,277-300`
- Modify: `scripts/Test-WorkflowAutomation.ps1:557-587`

**Interfaces:**
- Consumes: the three issue locations `issues`, `issues/closed`, and `issues/canceled`.
- Produces: the first `yyyy-MM-dd-<slug>[-NN]` name not present in any location.

- [ ] **Step 1: Add a failing archived-name collision test**

After the first issue has been moved to `closed`, create the same summary again and retain the existing assertion that its active name is suffixed `-02`. Then cancel that `-02` issue and create a third issue with the same summary:

```powershell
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
```

- [ ] **Step 2: Run the smoke test and verify RED**

Run `./scripts/Test-WorkflowAutomation.ps1`.

Expected: FAIL because creation reuses `2026-06-30-sendmail-error` after it has moved to `closed`, rather than choosing `-02` and then `-03`.

- [ ] **Step 3: Extend the unique-directory allocator**

Replace the candidate check inside `New-UniqueIssueDirectory` with:

```powershell
        $candidatePaths = @(
            (Join-Path $IssuesPath $candidateName),
            (Join-Path (Join-Path $IssuesPath 'closed') $candidateName),
            (Join-Path (Join-Path $IssuesPath 'canceled') $candidateName)
        )
        if (@($candidatePaths | Where-Object { Test-Path -LiteralPath $_ }).Count -gt 0) {
            continue
        }

        $candidate = $candidatePaths[0]
        try {
            New-Item -ItemType Directory -Path $candidate -ErrorAction Stop | Out-Null
            return $candidate
        }
        catch {
            if (Test-Path -LiteralPath $candidate) { continue }
            throw
        }
```

Also ensure both archives exist in the issue generator's directory loop:

```powershell
$issueClosedPath = Join-Path $issuesPath 'closed'
$issueCanceledPath = Join-Path $issuesPath 'canceled'
foreach ($dir in @($issuesPath, $issueTempPath, $issueTemplatePath, $issueClosedPath, $issueCanceledPath)) {
```

- [ ] **Step 4: Run tests and verify GREEN**

Run `./scripts/Test-WorkflowAutomation.ps1`.

Expected: PASS; the three same-date/same-summary issues resolve to the base name in `closed`, `-02` in `canceled`, and active `-03`.

- [ ] **Step 5: Commit only Task 3 changes**

```powershell
git add -p -- scripts/New-CustomerIssue.ps1 scripts/Test-WorkflowAutomation.ps1
git diff --cached --check
git diff --cached -- scripts/New-CustomerIssue.ps1 scripts/Test-WorkflowAutomation.ps1
git commit -m "fix: reserve archived customer issue names"
```

### Task 4: Synchronize Lifecycle Documentation

**Files:**
- Modify: `templates/customer/README.md:18-25`
- Modify: `templates/customer/AGENTS.md:12-22`
- Modify: `scripts/New-CustomerWorkspace.ps1:39-76,258-323`
- Modify: `scripts/Test-WorkflowAutomation.ps1:416-425,707-770`
- Modify: `README.md:7-31`

**Interfaces:**
- Consumes: existing managed sections delimited by `<!-- DXT: issue-intake:start -->` and `<!-- DXT: issue-intake:end -->`.
- Produces: exactly one current lifecycle section while preserving all text outside the markers.

- [ ] **Step 1: Add failing documentation synchronization assertions**

Update the README and AGENTS expectation arrays to require these exact terms and remove `Do not use status folders`:

```powershell
    $readmeIssueIntakeExpectedText = @(
        'issues/_temp',
        'issues/closed',
        'issues/canceled',
        'active issues directly under `issues`',
        'new issue through `_temp`'
    )
    $agentsIssueIntakeExpectedText = @(
        'scripts/New-CustomerIssue.ps1',
        'scripts/Set-CustomerIssueStatus.ps1',
        '-Status Closed',
        '-Status Canceled',
        '-Reason',
        'Do not reopen'
    )
```

Keep the existing marker-count assertions and custom-content preservation assertions. After a second generator run, continue requiring byte-for-byte equality so synchronization is idempotent.

- [ ] **Step 2: Run the smoke test and verify RED**

Run `./scripts/Test-WorkflowAutomation.ps1`.

Expected: FAIL because the templates and managed sections still prohibit `closed` and do not mention the status command.

- [ ] **Step 3: Synchronize managed sections and update documentation**

Replace `Add-ManagedMarkdownSectionIfMissing` with `Sync-ManagedMarkdownSection`:

```powershell
function Sync-ManagedMarkdownSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$StartMarker,
        [Parameter(Mandatory)][string]$EndMarker,
        [Parameter(Mandatory)][string]$Section
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $existingText = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $startCount = ([regex]::Matches($existingText, [regex]::Escape($StartMarker))).Count
    $endCount = ([regex]::Matches($existingText, [regex]::Escape($EndMarker))).Count
    if ($startCount -ne $endCount -or $startCount -gt 1) {
        throw "Managed issue section markers are invalid: $Path"
    }

    $normalizedSection = $Section.Trim() + [Environment]::NewLine
    if ($startCount -eq 1) {
        $pattern = '(?s)' + [regex]::Escape($StartMarker) + '.*?' + [regex]::Escape($EndMarker) + '(\r?\n)?'
        $updatedText = [regex]::Replace(
            $existingText,
            $pattern,
            [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $normalizedSection },
            1
        )
    }
    else {
        $separator = if ($existingText.Length -eq 0) { '' } elseif ($existingText -match '(\r\n|\n|\r)$') { [Environment]::NewLine } else { [Environment]::NewLine + [Environment]::NewLine }
        $updatedText = $existingText + $separator + $normalizedSection
    }

    if ($updatedText -ne $existingText) {
        Set-Content -LiteralPath $Path -Value $updatedText -Encoding UTF8 -NoNewline
    }
}
```

Rename both call sites to `Sync-ManagedMarkdownSection`. Set the README managed section to:

```markdown
<!-- DXT: issue-intake:start -->
## Issue Lifecycle

- Put customer-provided issue files under `issues/_temp` and tell Codex `{{ISSUE_INTAKE_PHRASE}}`.
- The issue generator keeps active issues directly under `issues` and uses `source/` and `evidence/` inside each issue.
- Completed issues move to `issues/closed`; canceled issues move to `issues/canceled`.
- Do not reopen archived issues. Start follow-up work as a new issue through `_temp`.
<!-- DXT: issue-intake:end -->
```

Set the AGENTS managed section to:

```markdown
<!-- DXT: issue-intake:start -->
## Issue Lifecycle

- For intake, inspect `issues/_temp`, summarize the files, and call `scripts/New-CustomerIssue.ps1`.
- Keep active issues directly under `issues`.
- For completion, call `scripts/Set-CustomerIssueStatus.ps1` with `-Status Closed` and a non-empty `-Reason`.
- For cancellation, call the same script with `-Status Canceled` and a non-empty `-Reason`.
- Do not reopen or reclassify archived issues. Put required source material in `_temp` and create a new issue for follow-up work.
<!-- DXT: issue-intake:end -->
```

Apply the same content to `templates/customer/README.md` and `templates/customer/AGENTS.md`. Update root `README.md` layout entries to include `issues/closed` and `issues/canceled`, and add close/cancel steps after issue processing.

Use these exact root README layout entries:

```markdown
- `customers/<customer>/issues/_temp`: temporary intake folder for new customer issue files
- `customers/<customer>/issues/yyyy-MM-dd-<slug>`: active per-issue working folder created from `_temp`
- `customers/<customer>/issues/closed/yyyy-MM-dd-<slug>`: completed issue archive
- `customers/<customer>/issues/canceled/yyyy-MM-dd-<slug>`: canceled issue archive
```

Add these exact lifecycle steps after the existing issue-creation step:

```markdown
6. When work is complete, call `scripts/Set-CustomerIssueStatus.ps1` with `-Status Closed` and a reason; the full issue folder moves to `issues/closed`.
7. When work is abandoned, call the same script with `-Status Canceled` and a reason; the full issue folder moves to `issues/canceled`.
8. Archived issues are not reopened. Put required source material in `_temp` and create a new issue for follow-up work.
```

Renumber the existing commit, release export, and VM steps to 9, 10, and 11.

- [ ] **Step 4: Run tests and documentation checks**

Run:

```powershell
.\scripts\Test-WorkflowAutomation.ps1
git diff --check
```

Expected: smoke test PASS; each managed marker occurs once; custom text outside the section remains; `git diff --check` emits no errors.

- [ ] **Step 5: Commit only Task 4 changes**

```powershell
git add -p -- README.md templates/customer/README.md templates/customer/AGENTS.md scripts/New-CustomerWorkspace.ps1 scripts/Test-WorkflowAutomation.ps1
git diff --cached --check
git diff --cached
git commit -m "docs: document customer issue archives"
```

Expected staged diff: lifecycle documentation and managed-section synchronization only.

### Task 5: Apply and Verify Real Customer Migration

**Files:**
- Local generated data only: `customers/<customer>/issues/**` (ignored by the root repository)

**Interfaces:**
- Consumes: all customer codes in `config/customers.json`.
- Produces: archive directories for all configured customers and migration of exactly the four previously identified `Completed` issues.

- [ ] **Step 1: Run the full automated suite before touching real customer data**

```powershell
.\scripts\Test-WorkflowAutomation.ps1
git diff --check
```

Expected: PASS and no whitespace errors. Do not proceed to real customer data if either command fails.

- [ ] **Step 2: Capture the pre-migration inventory**

```powershell
$before = Get-ChildItem -LiteralPath customers -Directory | ForEach-Object {
    $customer = $_.Name
    $issues = Join-Path $_.FullName 'issues'
    if (Test-Path -LiteralPath $issues) {
        Get-ChildItem -LiteralPath $issues -Directory | Where-Object { $_.Name -notin @('_temp','_template','closed','canceled') } | ForEach-Object {
            $readme = Join-Path $_.FullName 'README.md'
            if (Test-Path -LiteralPath $readme -PathType Leaf) {
                $status = Select-String -LiteralPath $readme -Pattern '^- Status:\s*(.+)$' -Encoding UTF8
                [pscustomobject]@{ Customer = $customer; Issue = $_.Name; Status = if ($status) { $status.Matches[0].Groups[1].Value } else { '<missing>' } }
            }
        }
    }
}
$before | Sort-Object Customer, Issue | Format-Table -AutoSize
```

Expected: exactly four rows with `Status` equal to `Completed`; record their customer and issue names in the terminal output.

- [ ] **Step 3: Regenerate all customer workspaces**

```powershell
$config = Get-Content -LiteralPath '.\config\customers.json' -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($customer in $config.customers.code) {
    .\scripts\New-CustomerWorkspace.ps1 -Customer $customer -Root (Get-Location).Path
}
```

Expected: all five commands complete without errors. Each invocation creates missing archives and migrates only `Completed` issues.

- [ ] **Step 4: Verify archive structure and migrated content**

```powershell
$config = Get-Content -LiteralPath '.\config\customers.json' -Raw -Encoding UTF8 | ConvertFrom-Json
$migrated = @()
foreach ($customer in $config.customers.code) {
    $issues = Join-Path (Join-Path (Join-Path (Get-Location).Path 'customers') $customer) 'issues'
    foreach ($archive in @('closed','canceled')) {
        $archivePath = Join-Path $issues $archive
        if (-not (Test-Path -LiteralPath $archivePath -PathType Container)) { throw "Missing archive: $archivePath" }
    }
    $migrated += Get-ChildItem -LiteralPath (Join-Path $issues 'closed') -Directory | ForEach-Object {
        $readme = Join-Path $_.FullName 'README.md'
        $text = Get-Content -LiteralPath $readme -Raw -Encoding UTF8
        if ($text -notmatch '(?m)^- Status:\s*Closed\s*$') { throw "Migrated README is not Closed: $readme" }
        if ($text -match '(?m)^- (Processed|Reason):') { throw "Legacy migration invented metadata: $readme" }
        [pscustomobject]@{ Customer = $customer; Issue = $_.Name }
    }
}
if ($migrated.Count -ne 4) { throw "Expected 4 migrated issues, found $($migrated.Count)." }
$migrated | Sort-Object Customer, Issue | Format-Table -AutoSize
```

Expected: five customers have both archive folders, and the four legacy issues appear under `closed` without `Processed` or `Reason` metadata.

- [ ] **Step 5: Final repository verification and handoff**

```powershell
.\scripts\Test-WorkflowAutomation.ps1
git diff --check
git status --short
```

Expected: tests PASS, no whitespace errors, and ignored customer migrations do not appear in root Git status. Report the four migrated issue paths and call out any pre-existing uncommitted files that remain.

No Git commit is required for `customers/**` because the root repository intentionally ignores generated customer workspaces. If any tracked verification fix was required, stage only that focused hunk, inspect `git diff --cached`, and commit it as `fix: verify customer issue archive rollout`.
