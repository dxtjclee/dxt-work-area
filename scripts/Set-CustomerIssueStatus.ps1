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

if ($Status -cnotin @('Closed', 'Canceled')) {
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
$destinationPath = Join-Path $archivePath $Issue
if (Test-Path -LiteralPath $destinationPath) { throw "Archive destination already exists: $destinationPath" }

$readmePath = Join-Path $sourcePath 'README.md'
if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) { throw "Issue README missing: $readmePath" }
$originalReadmeBytes = [System.IO.File]::ReadAllBytes($readmePath)
$originalReadme = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
$firstSectionPattern = [regex]'(?m)^## '
$firstSectionMatch = $firstSectionPattern.Match($originalReadme)
if ($firstSectionMatch.Success) {
    $readmePreamble = $originalReadme.Substring(0, $firstSectionMatch.Index)
    $readmeBody = $originalReadme.Substring($firstSectionMatch.Index)
}
else {
    $readmePreamble = $originalReadme
    $readmeBody = ''
}

$openStatusPattern = [regex]'(?m)^- Status: Open\r?$'
if ($openStatusPattern.Matches($readmePreamble).Count -ne 1) {
    throw "Active issue README must contain exactly one canonical Open line: $readmePath"
}

if (-not (Test-Path -LiteralPath $archivePath -PathType Container)) {
    New-Item -ItemType Directory -Path $archivePath -Force | Out-Null
}

$newline = if ($originalReadme.Contains("`r`n")) { "`r`n" } else { "`n" }
$metadata = "- Status: $Status${newline}- Processed: $Date${newline}- Reason: $($Reason.Trim())"
$staleDispositionPattern = [regex]'(?m)^- (?:Processed|Reason):[^\r\n]*(?:\r?\n)?'
$updatedPreamble = $staleDispositionPattern.Replace($readmePreamble, '')
$updatedPreamble = $openStatusPattern.Replace(
    $updatedPreamble,
    [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $metadata },
    1
)
$updatedReadme = $updatedPreamble + $readmeBody

try {
    Set-Content -LiteralPath $readmePath -Value $updatedReadme -Encoding UTF8 -NoNewline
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

    $rollbackRoot = if (Test-Path -LiteralPath $sourcePath -PathType Container) {
        $sourcePath
    }
    elseif (Test-Path -LiteralPath $destinationPath -PathType Container) {
        $destinationPath
    }
    else {
        $null
    }
    if ($rollbackRoot) {
        try { [System.IO.File]::WriteAllBytes((Join-Path $rollbackRoot 'README.md'), $originalReadmeBytes) }
        catch { [void]$rollbackErrors.Add("Failed to restore issue README: $($_.Exception.Message)") }
    }
    else {
        [void]$rollbackErrors.Add('Failed to restore issue README: no surviving issue directory was found.')
    }

    if ($rollbackErrors.Count -gt 0) {
        throw "Issue transition failed and rollback was incomplete. Original error: $($originalError.Exception.Message)$([Environment]::NewLine)$([string]::Join([Environment]::NewLine, $rollbackErrors))"
    }
    throw $originalError
}
