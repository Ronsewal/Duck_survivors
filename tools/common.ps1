Set-StrictMode -Version Latest

$ProjectRoot = Split-Path -Parent $PSScriptRoot

function Resolve-Godot {
    param([string]$GodotPath)
    if (-not $GodotPath) { $GodotPath = $env:GODOT_PATH }
    if (-not $GodotPath) {
        $localGodot = Join-Path $ProjectRoot '.tools\godot\godot.exe'
        if (Test-Path -LiteralPath $localGodot) { $GodotPath = $localGodot }
    }
    if (-not $GodotPath) {
        $command = Get-Command godot -ErrorAction SilentlyContinue
        if ($command) { $GodotPath = $command.Source }
    }
    if (-not $GodotPath -or -not (Test-Path -LiteralPath $GodotPath -PathType Leaf)) {
        throw 'Godot not found. Pass -GodotPath or set GODOT_PATH. See docs/setup_windows.md.'
    }
    return (Resolve-Path -LiteralPath $GodotPath).Path
}

function ConvertTo-NativeArgument {
    param([AllowEmptyString()][string]$Value)
    # Windows CommandLineToArgvW quoting, including trailing backslashes.
    return '"' + ([regex]::Replace(([regex]::Replace($Value, '(\\*)"', '$1$1\"')), '(\\+)$', '$1$1')) + '"'
}

function Invoke-CheckedProcess {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$LogName,
        [int]$ExpectedExitCode = 0,
        [int]$TimeoutSeconds = 120
    )
    $logDirectory = Join-Path $ProjectRoot '.tools\logs'
    New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    $stdout = Join-Path $logDirectory ($LogName + '.out')
    $stderr = Join-Path $logDirectory ($LogName + '.err')
    $argumentString = ($Arguments | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' '
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo.FileName = $FilePath
    $process.StartInfo.Arguments = $argumentString
    $process.StartInfo.WorkingDirectory = $ProjectRoot
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    $process.StartInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
    $process.Start() | Out-Null
    $readOutput = $process.StandardOutput.ReadToEndAsync()
    $readErrors = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $process.Kill()
        $process.WaitForExit()
        throw "$LogName timed out after $TimeoutSeconds seconds. See .tools/logs."
    }
    $process.WaitForExit()
    $output = $readOutput.Result
    $errorOutput = $readErrors.Result
    [IO.File]::WriteAllText($stdout, $output, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText($stderr, $errorOutput, [Text.Encoding]::UTF8)
    if ($output.Length -gt 8000) {
        Write-Host (($output -split '\r?\n' | Select-Object -Last 20) -join [Environment]::NewLine)
        Write-Host "Full output: .tools/logs/$LogName.out"
    } elseif ($output) { Write-Host $output.TrimEnd() }
    if ($errorOutput) { Write-Host $errorOutput.TrimEnd() }
    if ($process.ExitCode -ne $ExpectedExitCode) {
        throw "$LogName returned $($process.ExitCode); expected $ExpectedExitCode. See .tools/logs."
    }
    if (($output + $errorOutput) -match '(?m)(SCRIPT ERROR:|Parse Error:|^ERROR:)') {
        throw "$LogName reported an engine error despite its exit code. See .tools/logs."
    }
    return $output
}

function Assert-GodotVersion {
    param([string]$GodotPath)
    $version = Invoke-CheckedProcess -FilePath $GodotPath -Arguments @('--headless', '--version') -LogName 'version'
    if ($version.Trim() -notmatch '^4\.7\.2\.stable(?:\.|$)') {
        throw 'This project requires Godot 4.7.2 stable standard. Version substitution requires agreement.'
    }
}
