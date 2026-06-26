param(
    [string]$Root = (Resolve-Path (Join-Path (& { if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path } }) '..')).Path
)

$ErrorActionPreference = 'Stop'

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('dxt-workflow-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

try {
    Copy-Item -Path (Join-Path $Root 'config') -Destination (Join-Path $tempRoot 'config') -Recurse
    Copy-Item -Path (Join-Path $Root 'templates') -Destination (Join-Path $tempRoot 'templates') -Recurse
    Copy-Item -Path (Join-Path $Root 'scripts') -Destination (Join-Path $tempRoot 'scripts') -Recurse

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
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot -InitializeGit

    $awcRepo = Join-Path $tempRoot 'customers\pulmuone\repo\awc'
    $bmideReadmePath = Join-Path $tempRoot 'customers\pulmuone\repo\bmide\README.md'
    $customReadme = 'Custom BMIDE README must be preserved.'

    Set-Content -Path $bmideReadmePath -Value $customReadme -Encoding UTF8
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot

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

    & (Join-Path $tempRoot 'scripts\Export-ReleasePackage.ps1') `
        -Customer pulmuone `
        -ReleaseName 'smoke-release' `
        -BaseRef $baseTag `
        -TargetRef 'HEAD' `
        -Modules awc `
        -Root $tempRoot

    $manifestPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\manifest.json'
    $releaseFilePath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\smoke.txt'
    $renamedReleaseFilePath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\renamed.txt'
    $oldRenameSourcePath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\files\old-name.txt'
    $changedFilesPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\changed-files.txt'
    $deletedFilesPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\modules\awc\deleted-files.txt'
    $knowledgeBasePath = Join-Path $tempRoot 'siemens\knowledge_base\teamcenter-overview.md'
    $releaseNotesPath = Join-Path $tempRoot 'customers\pulmuone\release\smoke-release\release-notes.md'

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

    if (-not (Test-Path $renamedReleaseFilePath)) {
        throw "Renamed release output file was not generated: $renamedReleaseFilePath"
    }

    if (Test-Path $oldRenameSourcePath) {
        throw "Old rename source file was unexpectedly included: $oldRenameSourcePath"
    }

    if (-not (Test-Path $releaseNotesPath)) {
        throw "Release notes missing: $releaseNotesPath"
    }

    if (-not (Test-Path $knowledgeBasePath)) {
        throw "Siemens knowledge base file missing: $knowledgeBasePath"
    }

    Write-Host "Smoke test passed: $tempRoot"
}
finally {
    Write-Host "Smoke test root retained for inspection: $tempRoot"
}
