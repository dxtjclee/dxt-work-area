param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$siemensRoot = Join-Path $Root 'siemens'
$directoryRelativePaths = @(
    'docs',
    'manuals\teamcenter',
    'manuals\active-workspace',
    'knowledge_base',
    'knowledge_base\raw',
    'support_cases',
    'support_cases\raw'
)

foreach ($relativePath in $directoryRelativePaths) {
    New-Item -ItemType Directory -Path (Join-Path $siemensRoot $relativePath) -Force | Out-Null
}

$templateRoot = Join-Path $Root 'templates\knowledge-base'
$knowledgeBaseRoot = Join-Path $siemensRoot 'knowledge_base'
$templateItems = Get-ChildItem -Path $templateRoot -Force -Recurse

foreach ($item in $templateItems) {
    $relativePath = $item.FullName.Substring($templateRoot.Length).TrimStart('\')
    $destination = Join-Path $knowledgeBaseRoot $relativePath

    if ($item.PSIsContainer) {
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        continue
    }

    $destinationDir = Split-Path -Path $destination -Parent
    if (-not (Test-Path $destinationDir)) {
        New-Item -ItemType Directory -Path $destinationDir -Force | Out-Null
    }

    if (-not (Test-Path $destination)) {
        Copy-Item -Path $item.FullName -Destination $destination
    }
}

Write-Output ("Siemens workspace ready: {0}" -f $siemensRoot)
