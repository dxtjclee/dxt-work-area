# Customer Issue Intake Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a customer-local issue intake workflow where files placed in `customers/<customer>/issues/_temp` are analyzed by Codex and moved into a new dated issue folder.

**Architecture:** Customer workspaces get a local `issues` area with `_temp`, `_template`, and per-issue folders directly under `issues`. A PowerShell script performs deterministic filesystem work: validates customer and issue summary names, creates a unique `YYYY-MM-DD-summary` folder, writes provided analysis markdown, moves all `_temp` content into `source`, and recreates `_temp`. Codex remains responsible for reading `_temp` content and providing the summary/request/analysis/worklog text to the script.

**Tech Stack:** PowerShell scripts, markdown templates, existing smoke test script, existing customer workspace template generator.

---

### Task 1: Customer Issue Template

**Files:**
- Create: `templates/customer/issues/_template/README.md`
- Create: `templates/customer/issues/_template/request.md`
- Create: `templates/customer/issues/_template/analysis.md`
- Create: `templates/customer/issues/_template/worklog.md`
- Modify: `templates/customer/README.md`
- Modify: `templates/customer/AGENTS.md`
- Modify: `scripts/New-CustomerWorkspace.ps1`
- Test: `scripts/Test-WorkflowAutomation.ps1`

- [ ] **Step 1: Add failing smoke-test assertions**

Add assertions after customer workspace creation in `scripts/Test-WorkflowAutomation.ps1` that verify:

```powershell
$issueTempPath = Join-Path $tempRoot 'customers\pulmuone\issues\_temp'
$issueTemplatePath = Join-Path $tempRoot 'customers\pulmuone\issues\_template'
if (-not (Test-Path $issueTempPath)) {
    throw "Customer issue temp folder was not generated: $issueTempPath"
}
if (-not (Test-Path $issueTemplatePath)) {
    throw "Customer issue template folder was not generated: $issueTemplatePath"
}
foreach ($templateFile in @('README.md', 'request.md', 'analysis.md', 'worklog.md')) {
    $path = Join-Path $issueTemplatePath $templateFile
    if (-not (Test-Path $path)) {
        throw "Customer issue template file missing: $path"
    }
}
Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/issues/_temp/input.log'
Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/issues/2026-06-30-sample-issue/README.md'
```

Run: `.\scripts\Test-WorkflowAutomation.ps1`

Expected: FAIL because `issues\_temp` and `issues\_template` are not generated yet.

- [ ] **Step 2: Create template files**

Create markdown templates with concrete sections:

`README.md`:
```markdown
# {{ISSUE_TITLE}}

- Customer: `{{CUSTOMER_CODE}}`
- Created: `{{CREATED_DATE}}`
- Source files: `source/`

## Summary

{{ISSUE_SUMMARY}}

## Current Status

Open
```

`request.md`:
```markdown
# Request

{{REQUEST_TEXT}}
```

`analysis.md`:
```markdown
# Analysis

{{ANALYSIS_TEXT}}
```

`worklog.md`:
```markdown
# Worklog

{{WORKLOG_TEXT}}
```

- [ ] **Step 3: Update customer generator**

Modify `scripts/New-CustomerWorkspace.ps1` so customer creation ensures these directories:

```powershell
(Join-Path $customerRoot 'issues'),
(Join-Path $customerRoot 'issues/_temp'),
(Join-Path $customerRoot 'issues/_template')
```

Then copy each issue template file into `issues/_template` only when the target file does not already exist.

- [ ] **Step 4: Update customer docs**

Update `templates/customer/README.md` and `templates/customer/AGENTS.md` to document:

- Put customer-provided issue files under `issues/_temp`.
- When the user says "이슈 만들어줘", inspect `_temp`, summarize it, create an issue folder under `issues`, move source files there, and leave `_temp` empty.
- Do not use status folders such as `open`, `waiting`, or `closed`.

- [ ] **Step 5: Verify**

Run: `.\scripts\Test-WorkflowAutomation.ps1`

Expected: PASS.

### Task 2: Issue Creation Script

**Files:**
- Create: `scripts/New-CustomerIssue.ps1`
- Modify: `scripts/Test-WorkflowAutomation.ps1`

- [ ] **Step 1: Add failing smoke-test coverage**

Add a smoke-test block that creates files under a generated customer's `issues/_temp`, then calls:

```powershell
& (Join-Path $tempRoot 'scripts\New-CustomerIssue.ps1') `
    -Customer pulmuone `
    -Summary 'SendMail error' `
    -RequestText 'Customer reported SendMail failure.' `
    -AnalysisText 'Log files indicate a mail dispatch failure.' `
    -WorklogText '- Created issue from temp intake.' `
    -Root $tempRoot `
    -Date '2026-06-30'
```

Verify:

```powershell
$issueRoot = Join-Path $tempRoot 'customers\pulmuone\issues\2026-06-30-sendmail-error'
if (-not (Test-Path $issueRoot)) { throw "Issue folder missing: $issueRoot" }
foreach ($file in @('README.md', 'request.md', 'analysis.md', 'worklog.md')) {
    if (-not (Test-Path (Join-Path $issueRoot $file))) { throw "Issue file missing: $file" }
}
if (-not (Test-Path (Join-Path $issueRoot 'source\input.log'))) {
    throw "Temp source file was not moved into issue source folder."
}
$remainingTempItems = Get-ChildItem -Path (Join-Path $tempRoot 'customers\pulmuone\issues\_temp') -Force
if ($remainingTempItems.Count -ne 0) {
    throw "Issue temp folder should be empty after issue creation."
}
```

Run: `.\scripts\Test-WorkflowAutomation.ps1`

Expected: FAIL because `New-CustomerIssue.ps1` does not exist.

- [ ] **Step 2: Implement script**

Create `scripts/New-CustomerIssue.ps1` with these parameters:

```powershell
param(
    [Parameter(Mandatory)]
    [string]$Customer,

    [Parameter(Mandatory)]
    [string]$Summary,

    [string]$RequestText = '',
    [string]$AnalysisText = '',
    [string]$WorklogText = '',
    [string]$Date = (Get-Date -Format 'yyyy-MM-dd'),
    [string]$Root = (Resolve-Path (Join-Path (& { if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path } }) '..')).Path
)
```

Implement helper functions:

- `Assert-SafeCustomerCode`: same rules as existing customer scripts.
- `ConvertTo-IssueSlug`: lowercase English text, convert whitespace to `-`, remove unsafe characters, collapse repeated `-`, trim `-`; preserve Korean letters and digits; fallback to `issue` if empty.
- `Get-UniqueIssuePath`: returns `YYYY-MM-DD-slug`, appending `-02`, `-03`, and so on when needed.
- `Write-IssueFile`: writes UTF-8 markdown.

Script behavior:

1. Resolve customer from `config/customers.json`.
2. Ensure `issues`, `issues/_temp`, and `issues/_template` exist.
3. Reject empty `_temp` with a clear error.
4. Create unique issue folder with `source` and `evidence` subfolders.
5. Move all direct contents of `_temp` into `source`.
6. Recreate `_temp` if needed.
7. Write `README.md`, `request.md`, `analysis.md`, and `worklog.md`.
8. Print `Issue created: <path>`.

- [ ] **Step 3: Verify**

Run: `.\scripts\Test-WorkflowAutomation.ps1`

Expected: PASS.

### Task 3: Existing Customers and Documentation

**Files:**
- Modify: `README.md`
- Generated local customer folders under `customers/<customer>/issues`
- Test: `scripts/Test-WorkflowAutomation.ps1`

- [ ] **Step 1: Add root README note**

Update `README.md` to mention the issue intake workflow:

- Put files in `customers/<customer>/issues/_temp`.
- Tell Codex "이슈 만들어줘".
- Codex analyzes `_temp`, calls `scripts/New-CustomerIssue.ps1`, moves files to a dated issue folder, and leaves `_temp` empty.

- [ ] **Step 2: Apply generator to existing customers**

Run:

```powershell
$config = Get-Content -Path '.\config\customers.json' -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($customer in $config.customers.code) {
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\New-CustomerWorkspace.ps1 -Customer $customer -Root 'C:\Users\ASUS\dxt-work-area'
}
```

Expected: All existing customer workspaces get `issues/_temp` and `issues/_template`.

- [ ] **Step 3: Final verification**

Run:

```powershell
.\scripts\Test-WorkflowAutomation.ps1
git diff --check
```

Expected: smoke test passes and `git diff --check` reports no whitespace errors.
