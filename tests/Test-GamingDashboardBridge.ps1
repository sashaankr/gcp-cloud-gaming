#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path $repo 'powershell/Invoke-GamingDashboard.ps1'
$prior = $env:CLOUD_GAMING_RUNTIME_ROOT
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) ('gaming-bridge-test-' + [guid]::NewGuid().ToString('N'))
try {
    $env:CLOUD_GAMING_RUNTIME_ROOT = $temporary
    $response = '{"operation":"discover"}' | pwsh -NoProfile -NonInteractive -File $script
    if ($LASTEXITCODE -or ($response | ConvertFrom-Json).data.journal -ne 'NONE') { throw 'Empty session discovery did not return typed JSON.' }
    $response = '{"operation":"inspect","id":"1234abcd;Write-Output injected"}' | pwsh -NoProfile -NonInteractive -File $script
    if ($LASTEXITCODE -ne 1 -or $response -cne '{"ok":false}') { throw 'Bridge accepted an invalid run identifier.' }
    $response = '{"operation":"plan","configuration":{"project":"bad;whoami","machine":"g2-standard-4","region":"Singapore","minutes":60,"streaming":false}}' |
        pwsh -NoProfile -NonInteractive -File $script
    if ($LASTEXITCODE -ne 1 -or $response -cne '{"ok":false}') { throw 'Bridge accepted a non-project command argument.' }
    'PASS: structured PowerShell discovery and injection rejection.'
} finally {
    $env:CLOUD_GAMING_RUNTIME_ROOT = $prior
}
