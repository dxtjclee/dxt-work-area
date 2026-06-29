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
        [string]$Label
    )

    $failed = $false
    try {
        & $Command
    }
    catch {
        $failed = $true
    }

    if (-not $failed) {
        throw "Expected command to fail: $Label"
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

    $customerAgentsPath = Join-Path $tempRoot 'customers\pulmuone\AGENTS.md'
    if (-not (Test-Path $customerAgentsPath)) {
        throw "Customer AGENTS.md was not generated: $customerAgentsPath"
    }

    $customerAgentsText = Get-Content -Path $customerAgentsPath -Raw -Encoding UTF8
    if ($customerAgentsText -notmatch 'one customer workspace per Codex session') {
        throw "Customer AGENTS.md does not include one-customer-per-session guidance."
    }

    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/README.md'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/.gitignore'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/docs/notes/work.md'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/refs/reference.md'
    Assert-GitIgnored -Root $tempRoot -RelativePath 'customers/pulmuone/release/smoke-release/manifest.json'

    $awcRepo = Join-Path $tempRoot 'customers\pulmuone\repo\awc'
    Assert-GitIgnored -Root $awcRepo -RelativePath '.understand-anything/knowledge-graph.json'
    Assert-GitIgnored -Root $awcRepo -RelativePath 'src/.understand-anything/knowledge-graph.json'
    Assert-GitIgnored -Root $awcRepo -RelativePath 'docs/local-private/secret.txt'
    Assert-GitIgnored -Root $awcRepo -RelativePath '.env'

    $customerReadmePath = Join-Path $tempRoot 'customers\pulmuone\README.md'
    $customerGitignorePath = Join-Path $tempRoot 'customers\pulmuone\.gitignore'
    $bmideReadmePath = Join-Path $tempRoot 'customers\pulmuone\repo\bmide\README.md'
    $customCustomerReadme = 'Custom customer README must be preserved.'
    $customCustomerGitignore = 'custom-generated-ignore-rule'
    $customReadme = 'Custom BMIDE README must be preserved.'

    Set-Content -Path $customerReadmePath -Value $customCustomerReadme -Encoding UTF8
    Set-Content -Path $customerGitignorePath -Value $customCustomerGitignore -Encoding UTF8
    Set-Content -Path $bmideReadmePath -Value $customReadme -Encoding UTF8
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot

    $actualCustomerReadme = (Get-Content -Path $customerReadmePath -Raw -Encoding UTF8).Trim()
    if ($actualCustomerReadme -ne $customCustomerReadme) {
        throw "Existing customer README was overwritten unexpectedly: $customerReadmePath"
    }

    $actualCustomerGitignore = (Get-Content -Path $customerGitignorePath -Raw -Encoding UTF8).Trim()
    if ($actualCustomerGitignore -ne $customCustomerGitignore) {
        throw "Existing customer .gitignore was overwritten unexpectedly: $customerGitignorePath"
    }

    $actualReadme = (Get-Content -Path $bmideReadmePath -Raw -Encoding UTF8).Trim()
    if ($actualReadme -ne $customReadme) {
        throw "Existing module README was overwritten unexpectedly: $bmideReadmePath"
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
    Write-Host "Smoke test root retained for inspection: $tempRoot"
}
