param([string]$GodotPath)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

try {
    $engine = Resolve-Godot $GodotPath
    $project = Join-Path $ProjectRoot ('.local\designer_editor_check\run-' + [Guid]::NewGuid().ToString('N'))
    Write-Host "Designer editor verification project: $project"
    New-Item -ItemType Directory -Path $project -Force | Out-Null
    foreach ($name in @('addons','assets','components','data','scenes','scripts','ui')) {
        Copy-Item -LiteralPath (Join-Path $ProjectRoot $name) -Destination $project -Recurse -Force
    }
    $probe = Join-Path $project 'addons\toolkit_probe'
    New-Item -ItemType Directory -Path $probe -Force | Out-Null
    foreach ($name in @('plugin.cfg','probe.gd','probe_runtime.gd')) {
        Copy-Item -LiteralPath (Join-Path $ProjectRoot "tests\fixtures\designer_editor\$name") -Destination $probe -Force
    }
    $settings = [IO.File]::ReadAllText((Join-Path $ProjectRoot 'project.godot'))
    $settings = $settings.Replace('"res://addons/designer_toolkit/plugin.cfg")','"res://addons/designer_toolkit/plugin.cfg", "res://addons/toolkit_probe/plugin.cfg")')
    [IO.File]::WriteAllText((Join-Path $project 'project.godot'), $settings, (New-Object Text.UTF8Encoding($false)))
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless','--editor','--path',$project,'--import') -LogName 'designer_probe_import' | Out-Null
    $output = Invoke-CheckedProcess -FilePath $engine -Arguments @('--editor','--single-window','--resolution','1280x900','--path',$project,'res://scenes/maps/core_map.tscn','--quit-after','2500','--','--probe-toolkit') -LogName 'designer_probe' -TimeoutSeconds 160
    if ($output -notmatch 'TOOLKIT RESULT: \d+ checks, 0 failures') { throw 'Designer editor verification did not finish successfully.' }
    $runtimeOutput = Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless','--path',$project,'--script','res://addons/toolkit_probe/probe_runtime.gd') -LogName 'designer_probe_runtime'
    if ($runtimeOutput -notmatch 'TOOLKIT RUNTIME RESULT: 2 checks, 0 failures') { throw 'Authored upgrade and perk did not appear in the restarted game.' }
    exit 0
} catch {
    Write-Error -ErrorAction Continue $_
    exit 1
}
