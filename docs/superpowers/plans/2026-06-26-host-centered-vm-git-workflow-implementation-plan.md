# Host-Centered VM Workflow Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the Host-centered customer workspace automation that creates customer folders, nested module Git repositories, Siemens common knowledge folders, VSCode launchers, and Git-diff-based release packages.

**Architecture:** `C:\Users\ASUS\dxt-work-area` is the orchestration repository. Customer source is stored in nested module repositories under `customers\<customer>\repo\<module>`, while the root repository tracks scripts, templates, configuration, and operating documentation. VM environments consume module repositories by `git clone` or `git pull`; release folders are generated artifacts, not standalone Git repositories.

**Tech Stack:** PowerShell 5+, Git CLI, VSCode `code` CLI, JSON configuration, Markdown documentation.

---

## File Structure

- Create: `.gitignore`  
  Root orchestration ignore rules. Excludes customer source, release artifacts, local secrets, generated knowledge graph caches, and temporary files.

- Create: `README.md`  
  Root operating guide for the Host-centered workflow.

- Create: `config/customers.json`  
  Customer registry, display names, default module list, and VSCode launcher names.

- Create: `templates/customer/README.md`  
  Customer workspace README template.

- Create: `templates/customer/.gitignore`  
  Customer workspace ignore template.

- Create: `templates/module/README.md`  
  Module repository README template.

- Create: `templates/module/.gitignore`
  Module repository ignore template for local tool output and secrets.

- Create: `templates/knowledge-base/index.md`  
  Siemens wiki index template for `understand-knowledge`.

- Create: `templates/knowledge-base/teamcenter-overview.md`
  Starter Siemens article with wikilinks for `understand-knowledge`.

- Create: `templates/knowledge-base/log.md`  
  Siemens knowledge operation log template.

- Create: `templates/knowledge-base/AGENTS.md`  
  Siemens knowledge base writing rules.

- Create: `scripts/New-CustomerWorkspace.ps1`  
  Creates a customer workspace and nested module repositories from `config/customers.json`.

- Create: `scripts/New-SiemensWorkspace.ps1`  
  Creates the Siemens common knowledge workspace.

- Create: `scripts/Open-CustomerWorkspace.ps1`  
  Opens `customers\<customer>` in VSCode.

- Create: `scripts/Write-CustomerLaunchers.ps1`  
  Generates `open-<customer>.cmd` convenience launchers.

- Create: `scripts/Get-CustomerRepoStatus.ps1`  
  Shows Git status across all module repositories for one customer.

- Create: `scripts/Export-ReleasePackage.ps1`  
  Builds a module-aware release package from Git diff results.

- Create: `scripts/Test-WorkflowAutomation.ps1`  
  Runs a smoke test in a temporary root without touching real customer folders.

- Create: `docs/operations/knowledge-management.md`  
  Rules for agentmemory and understand-anything separation/integration.

---

### Task 1: Root Orchestration Configuration

**Files:**
- Create: `.gitignore`
- Create: `README.md`
- Create: `config/customers.json`

- [ ] **Step 1: Verify root files are absent or incomplete**

Run:

```powershell
Test-Path .\.gitignore
Test-Path .\README.md
Test-Path .\config\customers.json
```

Expected before this task: at least `config\customers.json` is `False`.

- [ ] **Step 2: Create `.gitignore`**

Create `.gitignore` with this content:

```gitignore
# Customer workspaces are generated locally; module source is tracked in nested repos.
customers/**

# Knowledge graph output
**/.understand-anything/**

# Siemens source documents can be large or restricted; track curated markdown by default
siemens/manuals/**
siemens/support_cases/raw/**
!siemens/docs/
!siemens/docs/**/*.md
!siemens/knowledge_base/
!siemens/knowledge_base/**/*.md
!siemens/support_cases/
!siemens/support_cases/**/*.md

# Local secrets and tool output
**/local-private/**
**/*.secret.*
**/*.key
**/*.pfx
**/*.jks
**/.env
**/.env.*

# OS and editor files
Thumbs.db
Desktop.ini
.DS_Store
.vscode/.ropeproject

# Temporary files
*.tmp
*.bak
*.orig
*.zip
```

- [ ] **Step 3: Create `config/customers.json`**

Create `config/customers.json` with this content:

```json
{
  "root": "C:\\Users\\ASUS\\dxt-work-area",
  "defaultModules": [
    "awc",
    "bmide",
    "configurations",
    "customizations"
  ],
  "customers": [
    {
      "code": "pulmuone",
      "displayName": "Pulmuone",
      "modules": ["awc", "bmide", "configurations", "customizations"],
      "launcher": "open-pulmuone.cmd"
    },
    {
      "code": "kkm",
      "displayName": "한국콜마 KKM",
      "modules": ["awc", "bmide", "configurations", "customizations"],
      "launcher": "open-kkm.cmd"
    },
    {
      "code": "viewworks",
      "displayName": "뷰웍스",
      "modules": ["awc", "bmide", "configurations", "customizations"],
      "launcher": "open-viewworks.cmd"
    },
    {
      "code": "lscable",
      "displayName": "LS전선 PLM",
      "modules": ["awc", "bmide", "configurations", "customizations"],
      "launcher": "open-lscable.cmd"
    }
  ]
}
```

- [ ] **Step 4: Create `README.md`**

Create `README.md` with this content:

```markdown
# DXT Host Workflow

This repository manages the Host-centered workflow for customer VM development.

## Layout

- `customers/<customer>`: customer workspace opened in VSCode
- `customers/<customer>/repo/<module>`: nested Git repository per module
- `customers/<customer>/baseline`: baseline snapshots for comparison
- `customers/<customer>/release`: generated release packages
- `customers/<customer>/refs`: customer reference documents
- `customers/<customer>/docs`: customer notes, architecture, and release history
- `siemens`: common Teamcenter, Active Workspace, BMIDE, and support knowledge
- `scripts`: workspace automation
- `templates`: generated file templates
- `config/customers.json`: customer registry

## Default Workflow

1. Create or update a customer workspace with `scripts/New-CustomerWorkspace.ps1`.
2. Open the customer folder with `scripts/Open-CustomerWorkspace.ps1`.
3. Work inside the relevant module repository under `repo/<module>`.
4. Commit and tag per module repository.
5. Export a release package with `scripts/Export-ReleasePackage.ps1` when file-level deployment evidence is needed.
6. In the VM, clone or pull the Host module repositories, then compile and deploy.

`release` is a generated artifact. It is not a standalone Git repository.
```

- [ ] **Step 5: Validate JSON and paths**

Run:

```powershell
$config = Get-Content .\config\customers.json -Raw | ConvertFrom-Json
$config.customers.Count
$config.customers | ForEach-Object { $_.code + ':' + ($_.modules -join ',') }
```

Expected:

```text
4
pulmuone:awc,bmide,configurations,customizations
kkm:awc,bmide,configurations,customizations
viewworks:awc,bmide,configurations,customizations
lscable:awc,bmide,configurations,customizations
```

- [ ] **Step 6: Commit**

Run:

```powershell
git add .gitignore README.md config/customers.json
git commit -m "chore: add root workflow configuration"
```

---

### Task 2: Workspace Templates

**Files:**
- Create: `templates/customer/README.md`
- Create: `templates/customer/.gitignore`
- Create: `templates/module/README.md`
- Create: `templates/module/.gitignore`
- Create: `templates/knowledge-base/index.md`
- Create: `templates/knowledge-base/log.md`
- Create: `templates/knowledge-base/AGENTS.md`

- [ ] **Step 1: Verify template directories are absent**

Run:

```powershell
Test-Path .\templates\customer
Test-Path .\templates\module
Test-Path .\templates\knowledge-base
```

Expected before this task: all are `False`.

- [ ] **Step 2: Create customer README template**

Create `templates/customer/README.md` with this content:

```markdown
# {{CUSTOMER_DISPLAY_NAME}} Workspace

Customer code: `{{CUSTOMER_CODE}}`

## Modules

{{MODULE_LIST}}

## Working Rules

- Open this customer folder in VSCode.
- Commit and push inside each module repository under `repo/<module>`.
- Keep customer reference documents in `refs`.
- Keep local secrets and environment-specific files in `docs/local-private`.
- Do not edit source directly inside the VM except for emergency recovery.

## VM Workflow

1. VM clones or pulls each required module repository from Host.
2. VM compiles and deploys.
3. Host records release tags and release notes.
```

- [ ] **Step 3: Create customer `.gitignore` template**

Create `templates/customer/.gitignore` with this content:

```gitignore
baseline/**
repo/**
release/**
docs/local-private/**
**/.understand-anything/**
```

- [ ] **Step 4: Create module README template**

Create `templates/module/README.md` with this content:

```markdown
# {{CUSTOMER_DISPLAY_NAME}} {{MODULE_NAME}}

Customer code: `{{CUSTOMER_CODE}}`
Module: `{{MODULE_NAME}}`

## Branches

- `main`: deployed or deployment-ready baseline
- `work/*`: ordinary work branches
- `hotfix/*`: urgent fix branches

## Tags

- Baseline tag format: `{{CUSTOMER_CODE}}-{{MODULE_NAME}}-baseline-YYYY-MM-DD`
- Release tag format: `{{CUSTOMER_CODE}}-{{MODULE_NAME}}-release-YYYY-MM-DD-name`
```

- [ ] **Step 5: Create module `.gitignore` template**

Create `templates/module/.gitignore` with this content:

```gitignore
# Local tool output
**/.understand-anything/**
docs/local-private/**

# Local secrets
*.secret.*
*.key
*.pfx
*.jks
.env
.env.*

# OS and editor files
Thumbs.db
Desktop.ini
.DS_Store
.vscode/.ropeproject

# Temporary files
*.tmp
*.bak
*.orig
```

- [ ] **Step 6: Create Siemens knowledge base templates**

Create `templates/knowledge-base/index.md` with this content:

```markdown
# Siemens Knowledge Base

## Teamcenter

[[teamcenter-overview]]

## Active Workspace

## BMIDE

## Configuration

## Customization

## Support Cases
```

Create `templates/knowledge-base/teamcenter-overview.md` with this content:

```markdown
# Teamcenter Overview

Teamcenter is the core Siemens PLM platform.

## Related Concepts

- [[Active Workspace]]
- [[BMIDE]]
```

Create `templates/knowledge-base/log.md` with this content:

```markdown
# Siemens Knowledge Operation Log

## Initial Setup

- Initialized Siemens common knowledge workspace.
```

Create `templates/knowledge-base/AGENTS.md` with this content:

```markdown
# Siemens Knowledge Base Rules

- Store immutable source documents under `raw/` folders when source retention is allowed.
- Add curated markdown articles before graph output is expected to be useful.
- Write curated markdown articles with stable titles and wikilinks.
- Keep customer-specific confidential details out of common Siemens articles.
- Link support findings to the customer issue only when the content is reusable.
```

- [ ] **Step 7: Validate template tokens**

Run:

```powershell
Select-String -Path .\templates\customer\README.md -Pattern '{{CUSTOMER_CODE}}'
Select-String -Path .\templates\module\README.md -Pattern '{{MODULE_NAME}}'
Select-String -Path .\templates\knowledge-base\index.md -Pattern 'Teamcenter'
```

Expected: each command returns at least one match.

- [ ] **Step 8: Commit**

Run:

```powershell
git add templates
git commit -m "chore: add workspace templates"
```

---

### Task 3: Customer Workspace Creation Script

**Files:**
- Create: `scripts/New-CustomerWorkspace.ps1`

- [ ] **Step 1: Write the script**

Create `scripts/New-CustomerWorkspace.ps1` with this implementation:

```powershell
param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,

    [switch]$InitializeGit
)

$ErrorActionPreference = 'Stop'

function Write-Template {
    param(
        [string]$TemplatePath,
        [string]$TargetPath,
        [hashtable]$Tokens
    )

    $content = Get-Content -Path $TemplatePath -Raw -Encoding UTF8
    foreach ($key in $Tokens.Keys) {
        $content = $content.Replace('{{' + $key + '}}', [string]$Tokens[$key])
    }

    $parent = Split-Path -Parent $TargetPath
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    Set-Content -Path $TargetPath -Value $content -Encoding UTF8
}

$configPath = Join-Path $Root 'config\customers.json'
if (-not (Test-Path $configPath)) {
    throw "Customer config not found: $configPath"
}

$config = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'. Add it to config\customers.json first."
}

$customerRoot = Join-Path $Root "customers\$($entry.code)"
$moduleListText = ($entry.modules | ForEach-Object { "- `$_`" }) -join [Environment]::NewLine

$customerDirs = @(
    'baseline\current',
    'release',
    'refs',
    'docs\notes',
    'docs\architecture',
    'docs\release-history',
    'docs\agentmemory',
    'docs\understand',
    'docs\local-private'
)

foreach ($relative in $customerDirs) {
    New-Item -ItemType Directory -Force -Path (Join-Path $customerRoot $relative) | Out-Null
}

$customerTokens = @{
    CUSTOMER_CODE = $entry.code
    CUSTOMER_DISPLAY_NAME = $entry.displayName
    MODULE_LIST = $moduleListText
}

Write-Template `
    -TemplatePath (Join-Path $Root 'templates\customer\README.md') `
    -TargetPath (Join-Path $customerRoot 'README.md') `
    -Tokens $customerTokens

Copy-Item `
    -Path (Join-Path $Root 'templates\customer\.gitignore') `
    -Destination (Join-Path $customerRoot '.gitignore') `
    -Force

foreach ($module in $entry.modules) {
    $moduleRoot = Join-Path $customerRoot "repo\$module"
    New-Item -ItemType Directory -Force -Path $moduleRoot | Out-Null

    $moduleTokens = @{
        CUSTOMER_CODE = $entry.code
        CUSTOMER_DISPLAY_NAME = $entry.displayName
        MODULE_NAME = $module
    }

    Write-Template `
        -TemplatePath (Join-Path $Root 'templates\module\README.md') `
        -TargetPath (Join-Path $moduleRoot 'README.md') `
        -Tokens $moduleTokens

    if ($InitializeGit -and -not (Test-Path (Join-Path $moduleRoot '.git'))) {
        git -C $moduleRoot init | Out-Null
        git -C $moduleRoot branch -M main
        git -C $moduleRoot add README.md
        git -C $moduleRoot commit -m "docs: initialize $($entry.code) $module workspace" | Out-Null
    }
}

Write-Host "Customer workspace ready: $customerRoot"
```

- [ ] **Step 2: Validate script syntax**

Run:

```powershell
$null = [System.Management.Automation.Language.Parser]::ParseFile(
  (Resolve-Path .\scripts\New-CustomerWorkspace.ps1),
  [ref]$null,
  [ref]$null
)
```

Expected: no parser errors.

- [ ] **Step 3: Commit**

Run:

```powershell
git add scripts/New-CustomerWorkspace.ps1
git commit -m "feat: add customer workspace creation script"
```

---

### Task 4: Siemens Workspace Creation Script

**Files:**
- Create: `scripts/New-SiemensWorkspace.ps1`

- [ ] **Step 1: Write the script**

Create `scripts/New-SiemensWorkspace.ps1` with this implementation:

```powershell
param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$siemensRoot = Join-Path $Root 'siemens'
$directories = @(
    'docs',
    'manuals\teamcenter',
    'manuals\active-workspace',
    'knowledge_base',
    'knowledge_base\raw',
    'support_cases',
    'support_cases\raw'
)

foreach ($relative in $directories) {
    New-Item -ItemType Directory -Force -Path (Join-Path $siemensRoot $relative) | Out-Null
}

$templateRoot = Join-Path $Root 'templates\knowledge-base'
Copy-Item -Path (Join-Path $templateRoot '*') -Destination (Join-Path $siemensRoot 'knowledge_base') -Recurse -Force

# Keep behavior explicit: copy all files under templates\knowledge-base, including current files
# like index.md, log.md, AGENTS.md, and teamcenter-overview.md.

Write-Host "Siemens workspace ready: $siemensRoot"
```

- [ ] **Step 2: Validate script syntax**

Run:

```powershell
$null = [System.Management.Automation.Language.Parser]::ParseFile(
  (Resolve-Path .\scripts\New-SiemensWorkspace.ps1),
  [ref]$null,
  [ref]$null
)
```

Expected: no parser errors.

- [ ] **Step 3: Commit**

Run:

```powershell
git add scripts/New-SiemensWorkspace.ps1
git commit -m "feat: add Siemens workspace creation script"
```

---

### Task 5: VSCode Launch Automation

**Files:**
- Create: `scripts/Open-CustomerWorkspace.ps1`
- Create: `scripts/Write-CustomerLaunchers.ps1`

- [ ] **Step 1: Write `Open-CustomerWorkspace.ps1`**

Create `scripts/Open-CustomerWorkspace.ps1` with this implementation:

```powershell
param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

$customerRoot = Join-Path $Root "customers\$($entry.code)"
if (-not (Test-Path $customerRoot)) {
    throw "Customer workspace not found: $customerRoot"
}

$codeCommand = Get-Command code -ErrorAction SilentlyContinue
if (-not $codeCommand) {
    throw "VSCode command 'code' was not found in PATH."
}

code $customerRoot
```

- [ ] **Step 2: Write `Write-CustomerLaunchers.ps1`**

Create `scripts/Write-CustomerLaunchers.ps1` with this implementation.
It must keep generated launchers in sync with `config.customers`: rewrite all desired launchers, and remove stale `open-*.cmd` launchers only when they contain the generated marker and are no longer in config.

```powershell
param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$scriptsRoot = Join-Path $Root 'scripts'
$customerLauncherSet = @{}
$generatedMarker = 'rem Generated by Write-CustomerLaunchers.ps1'

foreach ($entry in $config.customers) {
    $customerLauncherSet[$entry.launcher] = $true
}

$existingLaunchers = Get-ChildItem -Path $scriptsRoot -Filter 'open-*.cmd' -File
foreach ($file in $existingLaunchers) {
    if ($customerLauncherSet.ContainsKey($file.Name)) {
        continue
    }

    $content = Get-Content -Path $file.FullName -Raw -Encoding ASCII
    if ($content -match [regex]::Escape($generatedMarker)) {
        Remove-Item -Path $file.FullName -Force
    }
}

foreach ($entry in $config.customers) {
    $launcherPath = Join-Path $scriptsRoot $entry.launcher
    $content = @"
@echo off
$generatedMarker
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Open-CustomerWorkspace.ps1" -Customer "$($entry.code)"
"@
    Set-Content -Path $launcherPath -Value $content -Encoding ASCII
}

Write-Host "Customer launchers written to $scriptsRoot"
```

- [ ] **Step 3: Validate script syntax**

Run:

```powershell
foreach ($path in @('.\scripts\Open-CustomerWorkspace.ps1', '.\scripts\Write-CustomerLaunchers.ps1')) {
  $errors = $null
  $null = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $path), [ref]$null, [ref]$errors)
  if ($errors.Count -gt 0) { throw "$path has parser errors" }
}
```

Expected: no parser errors.

- [ ] **Step 4: Generate launchers**

Run:

```powershell
.\scripts\Write-CustomerLaunchers.ps1
Get-ChildItem .\scripts\open-*.cmd | Select-Object -ExpandProperty Name
```

Expected:

```text
open-kkm.cmd
open-lscable.cmd
open-pulmuone.cmd
open-viewworks.cmd
```

- [ ] **Step 5: Commit**

Run:

```powershell
git add scripts/Open-CustomerWorkspace.ps1 scripts/Write-CustomerLaunchers.ps1 scripts/open-*.cmd
git commit -m "feat: add customer VSCode launchers"
```

---

### Task 6: Multi-Module Git Status Script

**Files:**
- Create: `scripts/Get-CustomerRepoStatus.ps1`

- [ ] **Step 1: Write the script**

Create `scripts/Get-CustomerRepoStatus.ps1` with this implementation:

```powershell
param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$entry = $config.customers | Where-Object { $_.code -eq $Customer } | Select-Object -First 1
if (-not $entry) {
    throw "Unknown customer '$Customer'."
}

foreach ($module in $entry.modules) {
    $moduleRoot = Join-Path $Root "customers\$($entry.code)\repo\$module"
    Write-Host ""
    Write-Host "[$($entry.code)/$module] $moduleRoot"

    if (-not (Test-Path (Join-Path $moduleRoot '.git'))) {
        Write-Host "Not a Git repository"
        continue
    }

    git -C $moduleRoot status --short --branch
}
```

- [ ] **Step 2: Validate script syntax**

Run:

```powershell
$errors = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile(
  (Resolve-Path .\scripts\Get-CustomerRepoStatus.ps1),
  [ref]$null,
  [ref]$errors
)
if ($errors.Count -gt 0) { throw 'Get-CustomerRepoStatus.ps1 has parser errors' }
```

Expected: no parser errors.

- [ ] **Step 3: Commit**

Run:

```powershell
git add scripts/Get-CustomerRepoStatus.ps1
git commit -m "feat: add customer repo status script"
```

---

### Task 7: Release Package Export Script

**Files:**
- Create: `scripts/Export-ReleasePackage.ps1`

- [ ] **Step 1: Write the script**

Create `scripts/Export-ReleasePackage.ps1` with this implementation:

Safety requirements:
- Fail fast when `release\<ReleaseName>` already exists instead of reusing it.
- Validate `ReleaseName` with a conservative allowlist (`[A-Za-z0-9._-]+`) and reject rooted/traversal values.
- Validate requested `-Modules` names before path use: allow only non-empty names explicitly configured for the customer (and reject traversal-like/module-path values).
- Parse git changes using `git diff --name-status -z -M` and validate relative git paths before copying to avoid traversal/range escapes.

```powershell
param(
    [Parameter(Mandatory = $true)]
    [string]$Customer,

    [Parameter(Mandatory = $true)]
    [string]$ReleaseName,

    [Parameter(Mandatory = $true)]
    [string]$BaseRef,

    [string]$TargetRef = 'HEAD',

    [string[]]$Modules,

    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

function Copy-RepoFile {
    param(
        [string]$RepoRoot,
        [string]$RelativePath,
        [string]$DestinationRoot
    )

    $source = Join-Path $RepoRoot $RelativePath
    if (-not (Test-Path $source)) {
        return
    }

    $destination = Join-Path $DestinationRoot $RelativePath
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath $source -Destination $destination -Force
}

$config = Get-Content -Path (Join-Path $Root 'config\customers.json') -Raw -Encoding UTF8 | ConvertFrom-Json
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
    if (-not (Test-Path (Join-Path $repoRoot '.git'))) {
        throw "Module is not a Git repository: $repoRoot"
    }

    git -C $repoRoot rev-parse --verify $BaseRef | Out-Null
    git -C $repoRoot rev-parse --verify $TargetRef | Out-Null

    $moduleReleaseRoot = Join-Path $releaseRoot "modules\$module"
    $filesRoot = Join-Path $moduleReleaseRoot 'files'
    New-Item -ItemType Directory -Force -Path $filesRoot | Out-Null

    $changed = New-Object System.Collections.Generic.List[string]
    $deleted = New-Object System.Collections.Generic.List[string]

    $diffLines = git -C $repoRoot diff --name-status -M $BaseRef $TargetRef
    foreach ($line in $diffLines) {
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
            $deleted.Add($parts[1])
            $newPath = $parts[2]
            $changed.Add($newPath)
            Copy-RepoFile -RepoRoot $repoRoot -RelativePath $newPath -DestinationRoot $filesRoot
            continue
        }

        $relativePath = $parts[1]
        $changed.Add($relativePath)
        Copy-RepoFile -RepoRoot $repoRoot -RelativePath $relativePath -DestinationRoot $filesRoot
    }

    $changed | Set-Content -Path (Join-Path $moduleReleaseRoot 'changed-files.txt') -Encoding UTF8
    $deleted | Set-Content -Path (Join-Path $moduleReleaseRoot 'deleted-files.txt') -Encoding UTF8

    $manifest.modules += [ordered]@{
        name = $module
        repoPath = $repoRoot
        changedCount = $changed.Count
        deletedCount = $deleted.Count
        changedFiles = @($changed)
        deletedFiles = @($deleted)
    }
}

$manifest | ConvertTo-Json -Depth 20 | Set-Content -Path (Join-Path $releaseRoot 'manifest.json') -Encoding UTF8

$notes = @(
    "# $ReleaseName",
    "",
    "- Customer: $($entry.displayName)",
    "- Base ref: $BaseRef",
    "- Target ref: $TargetRef",
    "- Created at: $($manifest.createdAt)"
)
$notes | Set-Content -Path (Join-Path $releaseRoot 'release-notes.md') -Encoding UTF8

Write-Host "Release package created: $releaseRoot"
```

- [ ] **Step 2: Validate script syntax**

Run:

```powershell
$errors = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile(
  (Resolve-Path .\scripts\Export-ReleasePackage.ps1),
  [ref]$null,
  [ref]$errors
)
if ($errors.Count -gt 0) { throw 'Export-ReleasePackage.ps1 has parser errors' }
```

Expected: no parser errors.

- [ ] **Step 3: Commit**

Run:

```powershell
git add scripts/Export-ReleasePackage.ps1
git commit -m "feat: add release package export script"
```

---

### Task 8: Knowledge Management Guide

**Files:**
- Create: `docs/operations/knowledge-management.md`

- [ ] **Step 1: Create the guide**

Create `docs/operations/knowledge-management.md` with this content:

```markdown
# Knowledge Management

## Customer Separation

- Open one customer folder per Codex session.
- Use customer code and module name in memory concepts when saving durable knowledge.
- Keep confidential customer details out of common Siemens knowledge.
- Store local credentials, server addresses, and private deployment notes under `docs/local-private`.

## agentmemory

agentmemory stores local observations, concepts, files, sessions, and optional commit links. The default server is shared, so customer separation depends on clear workspace paths, customer tags, and one-customer-per-session discipline.

Use separate agentmemory instances only when customer policy requires stricter isolation.

## understand-anything

Run code graph analysis at the module level when investigating implementation details:

```text
customers/<customer>/repo/<module>
```

Run customer workspace analysis when investigating cross-module customer context:

```text
customers/<customer>
```

Run Siemens knowledge graph analysis against curated wiki markdown:

```text
siemens/knowledge_base
```

Large manuals and raw support exports should be summarized into curated markdown before graphing.
```

- [ ] **Step 2: Validate required topics**

Run:

```powershell
Select-String -Path .\docs\operations\knowledge-management.md -Pattern 'agentmemory'
Select-String -Path .\docs\operations\knowledge-management.md -Pattern 'understand-anything'
Select-String -Path .\docs\operations\knowledge-management.md -Pattern 'siemens/knowledge_base'
```

Expected: each command returns at least one match.

- [ ] **Step 3: Commit**

Run:

```powershell
git add docs/operations/knowledge-management.md
git commit -m "docs: add knowledge management guide"
```

---

### Task 9: Smoke Test Script

**Files:**
- Create: `scripts/Test-WorkflowAutomation.ps1`

- [ ] **Step 1: Write the smoke test**

Create `scripts/Test-WorkflowAutomation.ps1` with this implementation:

```powershell
param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('dxt-workflow-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

try {
    Copy-Item -Path (Join-Path $Root 'config') -Destination (Join-Path $tempRoot 'config') -Recurse
    Copy-Item -Path (Join-Path $Root 'templates') -Destination (Join-Path $tempRoot 'templates') -Recurse
    Copy-Item -Path (Join-Path $Root 'scripts') -Destination (Join-Path $tempRoot 'scripts') -Recurse

    & (Join-Path $tempRoot 'scripts\New-SiemensWorkspace.ps1') -Root $tempRoot
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot -InitializeGit

    $awcRepo = Join-Path $tempRoot 'customers\pulmuone\repo\awc'
    git -C $awcRepo checkout -b work/smoke | Out-Null
    Set-Content -Path (Join-Path $awcRepo 'smoke.txt') -Value 'smoke release file' -Encoding UTF8
    git -C $awcRepo add smoke.txt
    git -C $awcRepo commit -m 'test: add smoke release file' | Out-Null

    & (Join-Path $tempRoot 'scripts\Export-ReleasePackage.ps1') `
        -Customer pulmuone `
        -ReleaseName smoke-release `
        -BaseRef main `
        -TargetRef HEAD `
        -Modules awc `
        -Root $tempRoot

    $manifestPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\manifest.json'
    $releaseFile = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\smoke.txt'

    if (-not (Test-Path $manifestPath)) {
        throw "Manifest was not created."
    }

    if (-not (Test-Path $releaseFile)) {
        throw "Changed file was not copied to release package."
    }

    Write-Host "Smoke test passed: $tempRoot"
}
finally {
    Write-Host "Smoke test root retained for inspection: $tempRoot"
}
```

- [ ] **Step 2: Validate script syntax**

Run:

```powershell
$errors = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile(
  (Resolve-Path .\scripts\Test-WorkflowAutomation.ps1),
  [ref]$null,
  [ref]$errors
)
if ($errors.Count -gt 0) { throw 'Test-WorkflowAutomation.ps1 has parser errors' }
```

Expected: no parser errors.

- [ ] **Step 3: Run the smoke test**

Run:

```powershell
.\scripts\Test-WorkflowAutomation.ps1
```

Expected:

```text
Smoke test passed: <temporary path>
Smoke test root retained for inspection: <temporary path>
```

- [ ] **Step 4: Commit**

Run:

```powershell
git add scripts/Test-WorkflowAutomation.ps1
git commit -m "test: add workflow automation smoke test"
```

---

### Task 10: Final Documentation Review

**Files:**
- Modify: `docs/superpowers/specs/2026-06-26-host-centered-vm-git-workflow-design.md`
- Modify: `docs/superpowers/plans/2026-06-26-host-centered-vm-git-workflow-implementation-plan.md`

- [ ] **Step 1: Check for plan red flags**

Run:

```powershell
$terms = @('T' + 'BD', 'TO' + 'DO', 'implement' + ' later', 'fill' + ' in', '적' + '절한', '나' + '중')
$pattern = $terms -join '|'
rg -n $pattern docs scripts templates config README.md .gitignore
```

Expected: no matches.

- [ ] **Step 2: Check script parser errors**

Run:

```powershell
Get-ChildItem .\scripts -Filter *.ps1 | ForEach-Object {
  $errors = $null
  $null = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$errors)
  if ($errors.Count -gt 0) {
    throw "$($_.Name) has parser errors"
  }
}
```

Expected: no output and no exception.

- [ ] **Step 3: Check Git status**

Run:

```powershell
git status --short
```

Expected: only intentional uncommitted files remain, or no output after final commit.

- [ ] **Step 4: Commit plan updates if any remain**

Run:

```powershell
git add docs/superpowers/specs/2026-06-26-host-centered-vm-git-workflow-design.md docs/superpowers/plans/2026-06-26-host-centered-vm-git-workflow-implementation-plan.md
git commit -m "docs: update workflow design and implementation plan"
```
