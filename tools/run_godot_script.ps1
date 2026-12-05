param(
    [Parameter(Mandatory = $true)][string]$Script,
    [string]$GodotPath,
    [switch]$Rendered,
    [string]$Resolution = '540x960',
    [string[]]$ScriptArguments = @()
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

try {
    $engine = Resolve-Godot $GodotPath
    $engineArguments = @('--path', $ProjectRoot, '--script', $Script)
    if ($Rendered) {
        $engineArguments += @('--resolution', $Resolution, '--position', '40,40')
    } else {
        $engineArguments += '--headless'
    }
    if ($ScriptArguments.Count -gt 0) {
        $engineArguments += '--'
        $engineArguments += $ScriptArguments
    }
    Invoke-CheckedProcess -FilePath $engine -Arguments $engineArguments -LogName 'custom_script' | Out-Null
    exit 0
} catch {
    Write-Error -ErrorAction Continue $_
    exit 1
}
