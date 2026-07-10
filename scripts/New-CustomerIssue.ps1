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

$ErrorActionPreference = 'Stop'

function Assert-SafeCustomerCode {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw 'Customer code is required.'
    }

    if ([System.IO.Path]::IsPathRooted($Value) -or $Value -match '[\\/]' -or $Value -match '\.\.') {
        throw "Customer code must be a safe path segment: $Value"
    }

    if ($Value -notmatch '^[A-Za-z0-9._-]+$') {
        throw "Customer code contains unsupported characters: $Value"
    }

    if ($Value -eq '.' -or $Value.EndsWith('.') -or $Value.EndsWith(' ')) {
        throw "Customer code must be a safe path segment: $Value"
    }

    if ($Value -match '^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$') {
        throw "Customer code must be a safe path segment: $Value"
    }
}

function ConvertTo-IssueSlug {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [string]$Text
    )

    $slug = ([string]$Text).ToLowerInvariant()
    $slug = [regex]::Replace($slug, '\s+', '-')
    $slug = [regex]::Replace($slug, '[^a-z\p{Nd}\p{IsHangulSyllables}\p{IsHangulJamo}\p{IsHangulCompatibilityJamo}-]+', '')
    $slug = [regex]::Replace($slug, '-{2,}', '-').Trim('-')

    if ([string]::IsNullOrWhiteSpace($slug)) {
        return 'issue'
    }

    if ($slug -match '^(con|prn|aux|nul|com[1-9]|lpt[1-9])$') {
        return "$slug-issue"
    }

    return $slug
}

function New-UniqueIssueDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$IssuesPath,

        [Parameter(Mandatory)]
        [string]$CreatedDate,

        [Parameter(Mandatory)]
        [string]$Slug
    )

    if ($CreatedDate -notmatch '^\d{4}-\d{2}-\d{2}$') {
        throw "Date must use yyyy-MM-dd format: $CreatedDate"
    }

    $baseName = "$CreatedDate-$Slug"
    for ($index = 1; ; $index++) {
        if ($index -eq 1) {
            $candidateName = $baseName
        }
        else {
            $candidateName = '{0}-{1:d2}' -f $baseName, $index
        }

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
    }
}

function Write-IssueFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Content
    )

    $parent = Split-Path -Path $Path -Parent
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }

    Set-Content -Path $Path -Value $Content -Encoding UTF8 -NoNewline
}

function Expand-IssueTemplate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TemplateText,

        [Parameter(Mandatory)]
        [hashtable]$Tokens
    )

    $placeholderPattern = [regex]'\{\{([A-Z][A-Z0-9_]*)\}\}'
    return $placeholderPattern.Replace(
        $TemplateText,
        [System.Text.RegularExpressions.MatchEvaluator]{
            param([System.Text.RegularExpressions.Match]$match)

            $tokenName = $match.Groups[1].Value
            if ($Tokens.ContainsKey($tokenName)) {
                return [string]$Tokens[$tokenName]
            }

            return $match.Value
        }
    )
}

function Add-MarkdownTextIfMissing {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Content,

        [Parameter(Mandatory)]
        [string]$Heading,

        [AllowNull()]
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $Content
    }

    if ($Content -match [regex]::Escape($Text)) {
        return $Content
    }

    return ($Content.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine + "## $Heading" + [Environment]::NewLine + [Environment]::NewLine + $Text + [Environment]::NewLine)
}

function Get-IssueFileContent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$FileName,

        [Parameter(Mandatory)]
        [string[]]$TemplateRoots,

        [Parameter(Mandatory)]
        [hashtable]$Tokens,

        [Parameter(Mandatory)]
        [string]$Fallback
    )

    foreach ($templateRoot in $TemplateRoots) {
        $templatePath = Join-Path $templateRoot $FileName
        if (Test-Path $templatePath) {
            $templateText = Get-Content -Path $templatePath -Raw -Encoding UTF8
            return Expand-IssueTemplate -TemplateText $templateText -Tokens $Tokens
        }
    }

    return Expand-IssueTemplate -TemplateText $Fallback -Tokens $Tokens
}

function Undo-PartialIssueCreation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$IssuePath,

        [Parameter(Mandatory)]
        [string]$IssueTempPath,

        [object[]]$MovedItems = @()
    )

    $errors = New-Object System.Collections.Generic.List[string]

    try {
        if (-not (Test-Path -LiteralPath $IssueTempPath -PathType Container)) {
            New-Item -ItemType Directory -Path $IssueTempPath -Force -ErrorAction Stop | Out-Null
        }
    }
    catch {
        [void]$errors.Add("Failed to recreate issue temp folder '$IssueTempPath': $($_.Exception.Message)")
    }

    for ($index = $MovedItems.Count - 1; $index -ge 0; $index--) {
        $movedItem = $MovedItems[$index]
        if (-not (Test-Path -LiteralPath $movedItem.Destination)) {
            continue
        }

        if (Test-Path -LiteralPath $movedItem.Original) {
            [void]$errors.Add("Cannot restore '$($movedItem.Destination)' because '$($movedItem.Original)' already exists.")
            continue
        }

        try {
            Move-Item -LiteralPath $movedItem.Destination -Destination $movedItem.Original -ErrorAction Stop
        }
        catch {
            [void]$errors.Add("Failed to restore '$($movedItem.Destination)' to '$($movedItem.Original)': $($_.Exception.Message)")
        }
    }

    $remainingMovedItems = @($MovedItems | Where-Object { Test-Path -LiteralPath $_.Destination })
    if ($remainingMovedItems.Count -eq 0) {
        try {
            if (Test-Path -LiteralPath $IssuePath) {
                Remove-Item -LiteralPath $IssuePath -Recurse -Force -ErrorAction Stop
            }
        }
        catch {
            [void]$errors.Add("Failed to remove incomplete issue folder '$IssuePath': $($_.Exception.Message)")
        }
    }
    else {
        [void]$errors.Add("Skipped removing incomplete issue folder '$IssuePath' because moved intake files remain there.")
    }

    return [string[]]$errors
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

Assert-SafeCustomerCode -Value $customerEntry.code

$customerRoot = Join-Path (Join-Path $Root 'customers') $customerEntry.code
$issuesPath = Join-Path $customerRoot 'issues'
$issueTempPath = Join-Path $issuesPath '_temp'
$issueTemplatePath = Join-Path $issuesPath '_template'
$issueClosedPath = Join-Path $issuesPath 'closed'
$issueCanceledPath = Join-Path $issuesPath 'canceled'

foreach ($dir in @($issuesPath, $issueTempPath, $issueTemplatePath, $issueClosedPath, $issueCanceledPath)) {
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

$tempItems = @(Get-ChildItem -LiteralPath $issueTempPath -Force)
if ($tempItems.Count -eq 0) {
    throw "No intake files found in issue temp folder: $issueTempPath"
}

$issueSlug = ConvertTo-IssueSlug -Text $Summary
$issuePath = $null
$movedItems = @()
$completed = $false

try {
    $issuePath = New-UniqueIssueDirectory -IssuesPath $issuesPath -CreatedDate $Date -Slug $issueSlug
    $sourcePath = Join-Path $issuePath 'source'
    $evidencePath = Join-Path $issuePath 'evidence'

    New-Item -ItemType Directory -Path $sourcePath -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path $evidencePath -ErrorAction Stop | Out-Null

    foreach ($item in $tempItems) {
        $destinationPath = Join-Path $sourcePath $item.Name
        Move-Item -LiteralPath $item.FullName -Destination $destinationPath -ErrorAction Stop
        $movedItems += [pscustomobject]@{
            Original = $item.FullName
            Destination = $destinationPath
        }
    }

    if (-not (Test-Path -LiteralPath $issueTempPath -PathType Container)) {
        New-Item -ItemType Directory -Path $issueTempPath -Force -ErrorAction Stop | Out-Null
    }

    $tokens = @{
        CUSTOMER_CODE = $customerEntry.code
        CREATED_DATE = $Date
        ISSUE_TITLE = $Summary
        ISSUE_SUMMARY = $Summary
        REQUEST_TEXT = $RequestText
        ANALYSIS_TEXT = $AnalysisText
        WORKLOG_TEXT = $WorklogText
    }

    $templateRoots = @(
        $issueTemplatePath,
        (Join-Path $Root 'templates/customer/issues/_template')
    )

    $fallbackReadme = @'
# {{ISSUE_TITLE}}

- Customer: `{{CUSTOMER_CODE}}`
- Created: `{{CREATED_DATE}}`
- Source files: `source/`

## Summary

{{ISSUE_SUMMARY}}

## Source Files

- `source/`: raw customer request, logs, screenshots, exports, and supporting files.
- `evidence/`: curated evidence generated during analysis.

## Request

See [request.md](request.md).

## Analysis

See [analysis.md](analysis.md).

## Worklog

See [worklog.md](worklog.md).
'@

    $fallbackRequest = @'
# Request

- Customer: `{{CUSTOMER_CODE}}`
- Created: `{{CREATED_DATE}}`
- Issue: {{ISSUE_TITLE}}

## Summary

{{ISSUE_SUMMARY}}

## Source Files

- `source/`:

## Raw Request

{{REQUEST_TEXT}}
'@

    $fallbackAnalysis = @'
# Analysis

- Customer: `{{CUSTOMER_CODE}}`
- Created: `{{CREATED_DATE}}`
- Issue: {{ISSUE_TITLE}}

## Summary

{{ISSUE_SUMMARY}}

## Findings

{{ANALYSIS_TEXT}}

## Evidence

- `evidence/`:

## Validation

- Pending.
'@

    $fallbackWorklog = @'
# Worklog

- Customer: `{{CUSTOMER_CODE}}`
- Created: `{{CREATED_DATE}}`
- Issue: {{ISSUE_TITLE}}

## Summary

{{ISSUE_SUMMARY}}

## Entries

{{WORKLOG_TEXT}}
'@

    $readmeContent = Get-IssueFileContent -FileName 'README.md' -TemplateRoots $templateRoots -Tokens $tokens -Fallback $fallbackReadme
    $requestContent = Get-IssueFileContent -FileName 'request.md' -TemplateRoots $templateRoots -Tokens $tokens -Fallback $fallbackRequest
    $analysisContent = Get-IssueFileContent -FileName 'analysis.md' -TemplateRoots $templateRoots -Tokens $tokens -Fallback $fallbackAnalysis
    $worklogContent = Get-IssueFileContent -FileName 'worklog.md' -TemplateRoots $templateRoots -Tokens $tokens -Fallback $fallbackWorklog

    $requestContent = Add-MarkdownTextIfMissing -Content $requestContent -Heading 'Issue Summary' -Text $Summary
    $requestContent = Add-MarkdownTextIfMissing -Content $requestContent -Heading 'Request Text' -Text $RequestText
    $analysisContent = Add-MarkdownTextIfMissing -Content $analysisContent -Heading 'Issue Summary' -Text $Summary
    $analysisContent = Add-MarkdownTextIfMissing -Content $analysisContent -Heading 'Analysis Text' -Text $AnalysisText
    $worklogContent = Add-MarkdownTextIfMissing -Content $worklogContent -Heading 'Issue Summary' -Text $Summary
    $worklogContent = Add-MarkdownTextIfMissing -Content $worklogContent -Heading 'Worklog Text' -Text $WorklogText

    Write-IssueFile -Path (Join-Path $issuePath 'README.md') -Content $readmeContent
    Write-IssueFile -Path (Join-Path $issuePath 'request.md') -Content $requestContent
    Write-IssueFile -Path (Join-Path $issuePath 'analysis.md') -Content $analysisContent
    Write-IssueFile -Path (Join-Path $issuePath 'worklog.md') -Content $worklogContent

    $completed = $true
    Write-Output ("Issue created: {0}" -f $issuePath)
}
catch {
    $originalError = $_
    if ($issuePath -and -not $completed) {
        $rollbackErrors = @(Undo-PartialIssueCreation -IssuePath $issuePath -IssueTempPath $issueTempPath -MovedItems $movedItems)
        if ($rollbackErrors.Count -gt 0) {
            $rollbackDetails = [string]::Join([Environment]::NewLine, $rollbackErrors)
            throw "Issue creation failed and rollback was incomplete. Original error: $($originalError.Exception.Message)$([Environment]::NewLine)$rollbackDetails"
        }
    }

    throw $originalError
}
finally {
    if (-not (Test-Path -LiteralPath $issueTempPath -PathType Container)) {
        New-Item -ItemType Directory -Path $issueTempPath -Force | Out-Null
    }
}
