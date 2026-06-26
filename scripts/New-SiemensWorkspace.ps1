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
$templateFiles = Get-ChildItem -Path $templateRoot -File -Recurse

foreach ($file in $templateFiles) {
    $relativePath = $file.FullName.Substring($templateRoot.Length).TrimStart('\')
    $destination = Join-Path (Join-Path $siemensRoot 'knowledge_base') $relativePath
    Copy-Item -Path $file.FullName -Destination $destination -Force
}

Write-Output ("Siemens workspace ready: {0}" -f $siemensRoot)
