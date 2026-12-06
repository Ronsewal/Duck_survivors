param(
    [string]$GodotPath,
    [switch]$VerifyFailurePath
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

try {
    $engine = Resolve-Godot $GodotPath
    Assert-GodotVersion $engine
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, '--editor', '--import') -LogName 'import' | Out-Null
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, '--script', 'res://tests/test_runner.gd') -LogName 'tests' | Out-Null
    if ($VerifyFailurePath) {
        $failureOutput = Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, '--script', 'res://tests/test_runner.gd', '--', '--force-failure') -LogName 'intentional_failure' -ExpectedExitCode 1
        if ($failureOutput -notmatch 'RESULT: \d+ checks, 1 failures') {
            throw 'The intentional failure did not produce exactly one failed check.'
        }
    }
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, '--quit-after', '3') -LogName 'startup' | Out-Null
    Invoke-CheckedProcess -FilePath $engine -Arguments @('--headless', '--path', $ProjectRoot, 'res://scenes/test_level.tscn', '--quit-after', '3') -LogName 'sandbox_startup' | Out-Null
    Write-Host 'All project checks passed.'
    exit 0
} catch {
    Write-Error -ErrorAction Continue $_
    exit 1
}
