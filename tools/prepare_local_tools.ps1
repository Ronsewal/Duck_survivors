param(
    [Parameter(Mandatory = $true)][string]$SourceGodotPath,
    [string]$TemplateDirectory
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

try {
    $sourceEngine = Resolve-Godot $SourceGodotPath
    Assert-GodotVersion $sourceEngine
    $sourceDirectory = Split-Path -Parent $sourceEngine
    if (-not $TemplateDirectory) {
        $candidates = @(
            (Join-Path $sourceDirectory 'editor_data\export_templates\4.7.2.stable'),
            (Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable')
        )
        foreach ($candidate in $candidates) {
            if (Test-Path -LiteralPath (Join-Path $candidate 'android_debug.apk')) {
                $TemplateDirectory = $candidate
                break
            }
        }
    }
    if (-not $TemplateDirectory) { throw 'Pass -TemplateDirectory containing Android templates for 4.7.2.stable.' }
    foreach ($templateName in @('android_debug.apk', 'android_release.apk')) {
        if (-not (Test-Path -LiteralPath (Join-Path $TemplateDirectory $templateName))) {
            throw "Template not found: $templateName"
        }
    }
    $destination = Join-Path $ProjectRoot '.tools\godot'
    if ($sourceDirectory -eq $destination) { throw 'Source already is the local tools copy.' }
    $templateDestination = Join-Path $destination 'editor_data\export_templates\4.7.2.stable'
    New-Item -ItemType Directory -Path $templateDestination -Force | Out-Null
    Copy-Item -LiteralPath $sourceEngine -Destination (Join-Path $destination 'godot.exe') -Force
    $steamLibrary = Join-Path $sourceDirectory 'steam_api64.dll'
    if (Test-Path -LiteralPath $steamLibrary) { Copy-Item -LiteralPath $steamLibrary -Destination $destination -Force }
    New-Item -ItemType File -Path (Join-Path $destination '._sc_') -Force | Out-Null
    foreach ($templateName in @('android_debug.apk', 'android_release.apk')) {
        Copy-Item -LiteralPath (Join-Path $TemplateDirectory $templateName) -Destination $templateDestination -Force
    }
    Assert-GodotVersion (Join-Path $destination 'godot.exe')
    Write-Host 'Portable build tools prepared in .tools/godot. No shared editor settings were changed.'
    exit 0
} catch {
    Write-Error -ErrorAction Continue $_
    exit 1
}
