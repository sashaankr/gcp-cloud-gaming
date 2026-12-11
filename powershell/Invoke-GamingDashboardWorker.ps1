#Requires -Version 7.0
param([Parameter(Mandatory)][string]$JobDirectory)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$requestPath = Join-Path $JobDirectory 'request.json'
$lock = $null
$receipt = @{ exitCode = $null; stdout = 'empty'; stderr = 'empty'; error = $null }
$result = $null
try {
    $session = Split-Path -Parent (Split-Path -Parent $JobDirectory)
    $lock = [IO.File]::Open((Join-Path $session 'dashboard-worker.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $self = Get-Process -Id $PID
    $owner = @{ pid = $PID; startTicks = $self.StartTime.ToUniversalTime().Ticks.ToString() }
    $owner | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $JobDirectory 'owner.tmp')
    Move-Item -LiteralPath (Join-Path $JobDirectory 'owner.tmp') -Destination (Join-Path $JobDirectory 'owner.json')
    $bridge = Join-Path $PSScriptRoot 'Invoke-GamingDashboard.ps1'
    $output = @(& (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File $bridge -RequestFile $requestPath 2>&1)
    $receipt.exitCode = $LASTEXITCODE
    if ($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) {
        $receipt.stderr = 'present (redacted)'
    }
    $stdout = ($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n"
    if ($stdout) {
        $receipt.stdout = 'invalid JSON (redacted)'
        if ($stdout.Length -le 65536) {
            try {
                $value = $stdout | ConvertFrom-Json
                if ($value.ok -is [bool]) {
                    $receipt.stdout = if ($value.ok) { 'success envelope' } else { 'failure envelope' }
                    if ($value.ok -and $receipt.exitCode -eq 0) { $result = $value }
                }
            } catch { }
        }
    }
} catch {
    $receipt.error = if (!$lock) { 'worker-lock-unavailable' } else { 'worker-infrastructure-failure' }
} finally {
    try {
        $receipt.result = $result
        $receipt | ConvertTo-Json -Depth 12 -Compress | Set-Content -LiteralPath (Join-Path $JobDirectory 'receipt.tmp')
        Move-Item -LiteralPath (Join-Path $JobDirectory 'receipt.tmp') -Destination (Join-Path $JobDirectory 'receipt.json')
    } finally {
        if ($lock) { $lock.Dispose() }
    }
}
