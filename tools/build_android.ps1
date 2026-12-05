param(
    [string]$GodotPath,
    [string]$AndroidSdkPath = $env:ANDROID_HOME,
    [string]$JavaSdkPath = $env:JAVA_HOME,
    [ValidateSet('Debug', 'Release')][string]$Configuration = 'Debug',
    [string]$OutputPath,
    [switch]$CheckEnvironmentOnly
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

try {
    $engine = Resolve-Godot $GodotPath
    Assert-GodotVersion $engine
    if (-not $AndroidSdkPath) { $AndroidSdkPath = $env:ANDROID_SDK_ROOT }
    if (-not $AndroidSdkPath -or -not (Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'platform-tools\adb.exe'))) {
        throw 'Android SDK not found. Pass -AndroidSdkPath or set ANDROID_HOME.'
    }
    if (-not $JavaSdkPath -or -not (Test-Path -LiteralPath (Join-Path $JavaSdkPath 'bin\java.exe'))) {
        throw 'JDK 17 not found. Pass -JavaSdkPath or set JAVA_HOME.'
    }
    # Configure only our portable copy, never change a shared Godot installation.
    $portableRoot = [IO.Path]::GetFullPath((Join-Path $ProjectRoot '.tools\godot'))
    if ((Split-Path -Parent $engine) -ne $portableRoot -or -not (Test-Path -LiteralPath (Join-Path $portableRoot '._sc_'))) {
        throw 'Android configuration requires the isolated portable copy in .tools/godot. See docs/setup_windows.md.'
    }
    $templateRoot = Join-Path $portableRoot 'editor_data\export_templates\4.7.2.stable'
    foreach ($templateName in @('android_debug.apk', 'android_release.apk')) {
        if (-not (Test-Path -LiteralPath (Join-Path $templateRoot $templateName))) {
            throw "Missing $templateName for Godot 4.7.2 stable. See docs/setup_windows.md."
        }
    }
    $env:ANDROID_HOME = (Resolve-Path -LiteralPath $AndroidSdkPath).Path
    $env:JAVA_HOME = (Resolve-Path -LiteralPath $JavaSdkPath).Path
    Invoke-CheckedProcess -FilePath (Join-Path $env:JAVA_HOME 'bin\java.exe') -Arguments @('-version') -LogName 'java' | Out-Null
    $javaLog = Get-Content -LiteralPath (Join-Path $ProjectRoot '.tools\logs\java.err') -Raw
    if ($javaLog -notmatch 'version "17\.') { throw 'JDK 17 is required by the project specification.' }
    if ($Configuration -eq 'Release' -and (-not $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH -or -not $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER -or -not $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD)) {
        throw 'Release signing requires GODOT_ANDROID_KEYSTORE_RELEASE_PATH, _USER and _PASSWORD. Do not put secrets in tracked files.'
    }
    # This file belongs exclusively to the disposable project-local build tools.
    $javaSettingPath = $env:JAVA_HOME.Replace('\', '/')
    $androidSettingPath = $env:ANDROID_HOME.Replace('\', '/')
    $settingsText = @"
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "$javaSettingPath"
export/android/android_sdk_path = "$androidSettingPath"
"@
    [IO.File]::WriteAllText((Join-Path $portableRoot 'editor_data\editor_settings-4.7.tres'), $settingsText, [Text.Encoding]::UTF8)
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, '--editor', '--import') -LogName 'build_import' | Out-Null
    if ($CheckEnvironmentOnly) {
        Write-Host 'Android exporter prerequisites checked. No APK was exported.'
        exit 0
    }
    $preset = if ($Configuration -eq 'Debug') { 'Android Debug' } else { 'Android' }
    $exportSwitch = if ($Configuration -eq 'Debug') { '--export-debug' } else { '--export-release' }
    if (-not $OutputPath) {
        $OutputPath = if ($Configuration -eq 'Debug') { 'builds/battle_duck_bootstrap_debug.apk' } else { 'builds/battle_duck_bootstrap.apk' }
    }
    if (-not [IO.Path]::IsPathRooted($OutputPath)) { $OutputPath = Join-Path $ProjectRoot $OutputPath }
    $OutputPath = [IO.Path]::GetFullPath($OutputPath)
    New-Item -ItemType Directory -Path (Split-Path -Parent $OutputPath) -Force | Out-Null
    # Require a newly produced artifact; preserve any previous build on failure.
    $pendingPath = Join-Path (Split-Path -Parent $OutputPath) ([IO.Path]::GetFileNameWithoutExtension($OutputPath) + '.' + [guid]::NewGuid().ToString('N') + '.pending.apk')
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, $exportSwitch, $preset, $pendingPath) -LogName 'export_android' -TimeoutSeconds 180 | Out-Null
    if (-not (Test-Path -LiteralPath $pendingPath) -or (Get-Item -LiteralPath $pendingPath).Length -eq 0) {
        throw 'Export did not produce an APK.'
    }
    Move-Item -LiteralPath $pendingPath -Destination $OutputPath -Force
    if (Test-Path -LiteralPath ($pendingPath + '.idsig')) {
        Remove-Item -LiteralPath ($pendingPath + '.idsig')
    }
    $artifact = Get-Item -LiteralPath $OutputPath
    Write-Host ('APK: {0} ({1} bytes)' -f $artifact.FullName, $artifact.Length)
    Write-Host ('SHA256: ' + (Get-FileHash -LiteralPath $OutputPath -Algorithm SHA256).Hash)
    Write-Host 'Device installation and startup still require a physical test.'
    exit 0
} catch {
    Write-Error -ErrorAction Continue $_
    exit 1
}
