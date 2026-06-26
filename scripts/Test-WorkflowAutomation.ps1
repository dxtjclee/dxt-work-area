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

    & (Join-Path $tempRoot 'scripts\New-SiemensWorkspace.ps1') -Root $tempRoot
    & (Join-Path $tempRoot 'scripts\New-CustomerWorkspace.ps1') -Customer pulmuone -Root $tempRoot -InitializeGit

    $awcRepo = Join-Path $tempRoot 'customers\pulmuone\repo\awc'
    $baseTag = 'smoke-base'

    git -C $awcRepo checkout -b work/smoke | Out-Null

    $baselinePath = Join-Path $awcRepo 'baseline.txt'
    Set-Content -Path $baselinePath -Value 'smoke baseline file' -Encoding UTF8
    git -C $awcRepo add baseline.txt | Out-Null
    git -C $awcRepo commit -m 'test: add baseline file' | Out-Null

    Set-Content -Path $baselinePath -Value 'smoke baseline file updated' -Encoding UTF8
    Set-Content -Path (Join-Path $awcRepo 'smoke.txt') -Value 'smoke release file' -Encoding UTF8
    git -C $awcRepo add baseline.txt smoke.txt | Out-Null

    git -C $awcRepo tag $baseTag | Out-Null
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
    $knowledgeBasePath = Join-Path $tempRoot 'siemens\knowledge_base\teamcenter-overview.md'

    if (-not (Test-Path $manifestPath)) {
        throw "manifest.json was not generated: $manifestPath"
    }

    $null = Get-Content -Path $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

    if (-not (Test-Path $releaseFilePath)) {
        throw "Release output file was not generated: $releaseFilePath"
    }

    if (-not (Test-Path $knowledgeBasePath)) {
        throw "Siemens knowledge base file missing: $knowledgeBasePath"
    }

    Write-Host "Smoke test passed: $tempRoot"
}
finally {
    Write-Host "Smoke test root retained for inspection: $tempRoot"
}
