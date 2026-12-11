#Requires -Version 7.0
function Get-OwnedGamingTunnel($Context) {
    $path = Join-Path $Context.Directory 'rdp-tunnel.json'
    if (!(Test-Path -LiteralPath $path)) { return }
    $record = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    $owned = Get-Process -Id $record.pid -ErrorAction SilentlyContinue
    if ($owned -and $owned.ProcessName -eq 'pwsh' -and $owned.StartTime.ToUniversalTime().Ticks.ToString() -eq $record.startTicks) {
        $record
    }
}

function Test-GamingTunnelListening($Record) {
    foreach ($listener in @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $Record.port -State Listen -ErrorAction SilentlyContinue)) {
        $pidCursor = $listener.OwningProcess
        for ($hop = 0; $hop -lt 8 -and $pidCursor; $hop++) {
            if ($pidCursor -eq $Record.pid) { return $true }
            $child = Get-CimInstance Win32_Process -Filter "ProcessId=$([int]$pidCursor)"
            $pidCursor = $child.ParentProcessId
        }
    }
    $false
}

function Stop-GamingDashboardRdp($Context) {
    $owned = Get-OwnedGamingTunnel $Context
    if ($owned) { & "$env:SystemRoot/System32/taskkill.exe" /PID $owned.pid /T /F *> $null }
    if (Get-OwnedGamingTunnel $Context) { throw 'The owned local tunnel is still running.' }
    Remove-Item -LiteralPath (Join-Path $Context.Directory 'rdp-tunnel.json') -ErrorAction SilentlyContinue
}

function Start-GamingDashboardRdp($Context) {
    if ($Context.Phase -ne 'WINNER' -or $Context.RunId -cnotmatch '^[a-f0-9]{8}$') { throw 'No running VM is available.' }
    $owned = Get-OwnedGamingTunnel $Context
    if (!$owned -or !(Test-GamingTunnelListening $owned)) {
        Stop-GamingDashboardRdp $Context
        $portProbe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $portProbe.Start()
        try { $port = $portProbe.LocalEndpoint.Port } finally { $portProbe.Stop() }
        $script = Join-Path $PSScriptRoot 'Connect-GamingPC.ps1'
        $ipLog = Join-Path $Context.Directory 'rdp-tunnel.log'
        $process = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -WindowStyle Hidden -PassThru `
            -ArgumentList "-NoProfile -NonInteractive -File `"$script`" -RunId $($Context.RunId) -LocalPort $port" `
            -RedirectStandardOutput $ipLog -RedirectStandardError "$ipLog.err"
        $owned = @{ pid = $process.Id; startTicks = $process.StartTime.ToUniversalTime().Ticks.ToString(); port = $port }
        try {
            $owned | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $Context.Directory 'rdp-tunnel.json')
            $timer = [Diagnostics.Stopwatch]::StartNew()
            while (!$process.HasExited -and $timer.Elapsed.TotalSeconds -lt 25) {
                if (Test-GamingTunnelListening $owned) { break }
                Start-Sleep -Milliseconds 500
            }
            if ($process.HasExited -or !(Test-GamingTunnelListening $owned)) { throw 'IAP tunnel did not start.' }
        } catch {
            Stop-GamingDashboardRdp $Context
            throw
        }
    }
    Start-Process -FilePath "$env:SystemRoot/System32/mstsc.exe" -ArgumentList "/v:127.0.0.1:$($owned.port)"
}
