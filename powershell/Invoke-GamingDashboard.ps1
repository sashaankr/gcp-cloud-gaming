#Requires -Version 7.0
[CmdletBinding()]
param([string]$RequestFile)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'GamingPC.Common.ps1')
. (Join-Path $PSScriptRoot 'GamingPC.Monitor.ps1')
. (Join-Path $PSScriptRoot 'GamingPC.Credentials.ps1')
. (Join-Path $PSScriptRoot 'GamingPC.Rdp.ps1')

function Get-DashboardRun {
    $active = foreach ($dir in Get-ChildItem -LiteralPath $GamingStateRoot -Directory -ErrorAction SilentlyContinue) {
        if ($dir.Name -notmatch '^[a-f0-9]{8}$') { continue }
        $entry = Get-Content -LiteralPath (Join-Path $dir.FullName 'execution.log') -Tail 1 -ErrorAction SilentlyContinue
        if ($entry -match ' (START|WINNER) ') { $dir.Name }
    }
    if (@($active | Where-Object { $_ }).Count -gt 1) { throw 'Multiple live journals require local recovery.' }
    if ($active) { Get-GamingContext $active }
}

function Get-DashboardStatus($context) {
    $status = Get-GamingStatus $context
    $checks = @{}
    $recoveredUnstarted = $false
    if ($context.Phase -eq 'SESSION_CLEAN') {
        $lines = @(Get-Content -LiteralPath (Join-Path $context.Directory 'execution.log'))
        $recoveredUnstarted = $lines.Count -eq 1 -and $lines[0] -match ' SESSION_CLEAN '
    }
    foreach ($name in 'L4','Driver','WDDM','VwsLicensed','Epic','Runtimes','RdpPolicies','AudioServices','SunshineService','StreamFirewall','ConsoleSession','ConsoleAudioEndpoint') {
        if ($null -ne $status.Checks.$name) { $checks[$name] = [bool]$status.Checks.$name }
    }
    $vmEnded = $null
    if (!$recoveredUnstarted -and ($context.Phase -eq 'SESSION_CLEAN' -or $status.Infrastructure -eq 'VM_ABSENT_CLEANUP_PENDING')) {
        $vmEnded = Get-GamingVmEnded $context
    }
    $rdpListening = if ($status.Infrastructure -eq 'QUERY_FAILED') { $null } else { $false }
    if ($status.Infrastructure -eq 'RUNNING') {
        try {
            $tunnel = Get-OwnedGamingTunnel $context
            if ($tunnel) { $rdpListening = Test-GamingTunnelListening $tunnel }
        } catch { $rdpListening = $null }
    }
    @{
        vmEndedUtc = $vmEnded; rdpListening = $rdpListening
        id = $context.RunId; journal = $context.Phase; recoveredUnstarted = $recoveredUnstarted; instance = $status.Instance; zone = $status.Zone
        machine = $context.Manifest.machine; minutes = $context.Manifest.sessionMinutes
        streaming = [bool]$context.Manifest.streaming; project = $context.Manifest.project
        infrastructure = $status.Infrastructure; guest = $status.GuestPhase; checks = $checks
        startUtc = $status.CloudStartedUtc; endUtc = $status.CloudDeletionUtc; locked = ((Get-DashboardLockState) -or (Test-DashboardWorkerLock $context.Directory))
    }
}

function Test-DashboardWorkerLock([string]$Directory) {
    $path = Join-Path $Directory 'dashboard-worker.lock'
    if (!(Test-Path -LiteralPath $path)) { return $false }
    try {
        $handle = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
        $handle.Dispose()
        return $false
    } catch [IO.IOException] { return $true }
}

function Get-DashboardLockState {
    $path = Join-Path $GamingStateRoot 'execution.lock'
    if (!(Test-Path -LiteralPath $path)) { return $false }
    try {
        $handle = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
        $handle.Dispose()
        return $false
    } catch [IO.IOException] { return $true }
}

function Invoke-DashboardOperation($request) {
    Assert-GamingRuntimeMigrated
    switch ($request.operation) {
        'preflight' {
            $found = @{}
            foreach ($command in 'gcloud.cmd','terraform','mstsc.exe') {
                $found[$command] = [bool](Get-Command $command -ErrorAction SilentlyContinue)
            }
            $auth = $false
            $projectValid = $false
            if ($found['gcloud.cmd']) {
                $accounts = @(& gcloud.cmd auth list --filter=status:ACTIVE '--format=value(account)' 2>$null)
                $auth = !$LASTEXITCODE -and $accounts.Count -eq 1 -and $accounts[0] -match '^[^@\s]+@[^@\s]+$'
                if ($auth -and $request.project -cmatch '^[a-z][a-z0-9-]{4,28}[a-z0-9]$') {
                    $foundId = & gcloud.cmd projects describe $request.project '--format=value(projectId)' 2>$null
                    $projectValid = !$LASTEXITCODE -and $foundId -ceq $request.project
                }
            }
            return @{ tools = $found; authenticated = $auth; projectValid = $projectValid }
        }
        'discover' {
            $active = Get-DashboardRun
            if ($active) { return Get-DashboardStatus $active }
            return @{ journal = 'NONE'; locked = Get-DashboardLockState }
        }
        'plan' {
            $c = $request.configuration
            if ($c.project -cnotmatch '^[a-z][a-z0-9-]{4,28}[a-z0-9]$' -or
                $c.machine -cnotin 'g2-standard-4','g2-standard-8' -or $c.region -cnotin 'Singapore','Taiwan' -or
                $c.minutes -isnot [long] -or $c.minutes -lt 15 -or $c.minutes -gt 480 -or $c.streaming -isnot [bool]) {
                throw 'Invalid plan configuration.'
            }
            if ((Get-DashboardRun) -or (Get-DashboardLockState)) { throw 'An active or unresolved session exists.' }
            $accounts = @(& gcloud.cmd auth list --filter=status:ACTIVE '--format=value(account)' 2>$null)
            if ($LASTEXITCODE -or $accounts.Count -ne 1 -or $accounts[0] -notmatch '^[^@\s]+@[^@\s]+$') { throw 'Sign in locally to gcloud.' }
            $project = & gcloud.cmd projects describe $c.project '--format=value(projectId)' 2>$null
            if ($LASTEXITCODE -or $project -cne $c.project) { throw 'Project is unavailable.' }
            Initialize-GamingRuntime | Out-Null
            New-Item -ItemType Directory -Path $GamingStateRoot -Force | Out-Null
            $review = Join-Path $GamingStateRoot ('review-' + [guid]::NewGuid().ToString('N') + '.txt')
            $plan = & $GamingRunner -Profile Gaming -Project $c.project -IapMember "user:$($accounts[0])" -GamingMachine $c.machine `
                -PrimaryRegion $c.region -SessionMinutes $c.minutes -EnableStreaming:$c.streaming -ReviewPath $review -Structured 3>$null 4>$null 5>$null 6>$null
            if (@($plan).Count -ne 1 -or $plan.RunId -cnotmatch '^[a-f0-9]{8}$') { throw 'Planning did not return a saved batch.' }
            $ctx = Get-GamingContext $plan.RunId
            Move-Item -LiteralPath $review -Destination (Join-Path $ctx.Directory 'dashboard-review.txt')
            return @{
                id = $ctx.RunId; hash = $ctx.ManifestHash.ToLowerInvariant()
                candidates = @($ctx.Manifest.candidates | ForEach-Object {
                    @{ zone = $_.zone; instance = $_.name; hash = $_.planHash.ToLowerInvariant() }
                })
            }
        }
    }
    if ($request.id -cnotmatch '^[a-f0-9]{8}$') { throw 'Invalid run identifier.' }
    $ctx = Get-GamingContext $request.id
    switch ($request.operation) {
        'review' {
            if ($ctx.Phase -ne 'PLAN_READY' -or $ctx.ManifestHash -ne $request.hash -or $request.hash -cnotmatch '^[a-f0-9]{64}$') { throw 'Plan is no longer current.' }
            $document = Join-Path $ctx.Directory 'dashboard-review.txt'
            if (!(Test-Path -LiteralPath $document)) { throw 'Local review is unavailable.' }
            Start-Process -FilePath "$env:SystemRoot/System32/notepad.exe" -ArgumentList "`"$document`""
            return @{ opened = $true }
        }
        'inspect' {
            $ownership = Join-Path $ctx.Directory 'dashboard-owned'
            if ($ctx.Phase -eq 'WINNER' -and (Test-Path -LiteralPath $ownership)) {
                if ((Get-Content -LiteralPath $ownership -Raw) -ne $ctx.ManifestHash) { throw 'The approved manifest changed.' }
                Start-GamingCleanupMonitor $ctx | Out-Null
            }
            return Get-DashboardStatus $ctx
        }
        'apply' {
            if ($request.hash -cnotmatch '^[a-f0-9]{64}$' -or $ctx.ManifestHash -ne $request.hash -or
                $ctx.Phase -ne 'PLAN_READY' -or $ctx.Manifest.gameDisk) { throw 'The reviewed batch changed.' }
            Set-Content -LiteralPath (Join-Path $ctx.Directory 'dashboard-owned') -Value $request.hash -NoNewline
            if ($request.generateCredentials -is [bool] -and $request.generateCredentials) {
                Set-Content -LiteralPath (Join-Path $ctx.Directory 'dashboard-credentials-approved') -Value $request.hash -NoNewline
            }
            & $GamingRunner -Apply -RunId $ctx.RunId -ApprovedManifestHash $request.hash *> $null
            $ctx = Get-GamingContext $ctx.RunId
            if ($ctx.Phase -eq 'WINNER') {
                try { Start-GamingCleanupMonitor $ctx | Out-Null }
                catch {
                    & $GamingRunner -StopWinner -RunId $ctx.RunId -ApprovedManifestHash $request.hash *> $null
                    throw 'Could not start the independent cleanup monitor.'
                }
            }
            return Get-DashboardStatus $ctx
        }
        'stop' {
            if ($request.hash -and ($request.hash -cnotmatch '^[a-f0-9]{64}$' -or $request.hash -ne $ctx.ManifestHash)) { throw 'The approved manifest changed.' }
            if ($ctx.Phase -eq 'PLAN_READY') {
                if (Get-DashboardLockState) { throw 'The original operation is still in progress.' }
                & $GamingRunner -StopWinner -RecoverUnstarted -RunId $ctx.RunId -ApprovedManifestHash $ctx.ManifestHash *> $null
                return Get-DashboardStatus (Get-GamingContext $ctx.RunId)
            }
            & (Join-Path $PSScriptRoot 'Stop-GamingPC.ps1') -RunId $ctx.RunId -Confirm:$false *> $null
            return Get-DashboardStatus (Get-GamingContext $ctx.RunId)
        }
        'prepare-credentials' { return Invoke-GamingDashboardCredentials $ctx }
        'credentials' { return Invoke-GamingDashboardCredentials $ctx -ReadOnly }
        'rdp' {
            if ((Get-GamingStatus $ctx).Infrastructure -ne 'RUNNING') { throw 'No running session.' }
            Start-GamingDashboardRdp $ctx
            $tunnel = Get-OwnedGamingTunnel $ctx
            if (!$tunnel -or !(Test-GamingTunnelListening $tunnel)) { throw 'The owned IAP tunnel is not listening.' }
            return @{ launched = $true }
        }
        'moonlight' {
            & (Join-Path $PSScriptRoot 'Connect-GamingPC.ps1') -RunId $ctx.RunId -Moonlight -Launch *> $null
            return @{ connected = $true }
        }
        default { throw 'Unknown operation.' }
    }
}

try {
        $raw = if ($RequestFile) { Get-Content -LiteralPath $RequestFile -Raw } else { [Console]::In.ReadToEnd() }
    $request = $raw | ConvertFrom-Json
    if ($RequestFile -and $request.operation -cnotin 'apply','stop','rdp') { throw 'Invalid worker operation.' }
    if ($request.operation -isnot [string]) { throw 'Invalid operation.' }
    $result = Invoke-DashboardOperation $request
    [Console]::Out.WriteLine((ConvertTo-Json -InputObject @{ ok = $true; data = $result } -Compress -Depth 8))
} catch {
    # Diagnostics can include Terraform, account names, guest data, or paths. Keep process output generic.
    [Console]::Out.WriteLine('{"ok":false}')
    exit 1
}
