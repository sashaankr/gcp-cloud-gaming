#Requires -Version 7.0
function Start-GamingCleanupMonitorInternal($Context) {
    $record = Join-Path $Context.Directory 'monitor.json'
    if (Test-Path -LiteralPath $record) {
        $saved = Get-Content -LiteralPath $record -Raw | ConvertFrom-Json
        $prior = Get-Process -Id $saved.pid -ErrorAction SilentlyContinue
        if ($prior -and $prior.StartTime.ToUniversalTime().Ticks.ToString() -eq $saved.startTicks) { return $prior }
    }
    $log = Join-Path $Context.Directory 'monitor.log'
    $process = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -WindowStyle Hidden -PassThru `
        -ArgumentList "-NoProfile -NonInteractive -File `"$GamingRunner`" -MonitorWinner -RunId $($Context.RunId) -ApprovedManifestHash $($Context.ManifestHash)" `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    @{ pid = $process.Id; startTicks = $process.StartTime.ToUniversalTime().Ticks.ToString() } |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $record
    $process
}

function Start-GamingCleanupMonitor($Context) {
    $lockFile = Join-Path $Context.Directory 'monitor-start.lock'
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        try {
            $handle = [IO.File]::Open($lockFile, 'OpenOrCreate', 'ReadWrite', 'None')
        } catch [IO.IOException] {
            Start-Sleep -Milliseconds 100
            continue
        }
        try { return Start-GamingCleanupMonitorInternal $Context }
        finally { $handle.Dispose() }
    }
    throw 'Could not acquire the cleanup monitor startup lock.'
}