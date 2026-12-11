#Requires -Version 7.0
function Remove-GamingDashboardCredentials([string]$Directory) {
    foreach ($name in 'windows-credential.dpapi','windows-credential.dpapi.tmp') {
        $path = Join-Path $Directory $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
}

function Invoke-GamingDashboardCredentials($Context, [switch]$ReadOnly) {
    if (!$IsWindows -or $Context.Phase -ne 'WINNER') { return @{ state = 'unavailable' } }
    $approval = Join-Path $Context.Directory 'dashboard-credentials-approved'
    if (!(Test-Path -LiteralPath $approval) -or (Get-Content -LiteralPath $approval -Raw) -ne $Context.ManifestHash) {
        return @{ state = 'unavailable' }
    }
    $recordPath = Join-Path $Context.Directory 'windows-credential.dpapi'
    $reservation = Join-Path $Context.Directory 'windows-credential.attempted'
    try {
        # Serialize with provisioning and teardown, including independent teardown.
        $lease = [IO.File]::Open((Join-Path $GamingStateRoot 'execution.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    } catch [IO.IOException] { return @{ state = 'retry' } }
    try {
        $current = Get-GamingContext $Context.RunId
        if ($current.Phase -ne 'WINNER' -or $current.ManifestHash -ne $Context.ManifestHash -or
            $current.Candidate.name -ne $Context.Candidate.name -or $current.Candidate.zone -ne $Context.Candidate.zone) {
            return @{ state = 'unavailable' }
        }
        $status = Get-GamingStatus $current
        if ($status.Infrastructure -ne 'RUNNING' -or !$status.CloudDeletionUtc -or !$status.CloudInstanceId) {
            return @{ state = 'retry' }
        }
        $now = [DateTimeOffset]::UtcNow
        $expiry = [DateTimeOffset]$status.CloudDeletionUtc
        if ($expiry -le $now) { return @{ state = 'unavailable' } }
        if (Test-Path -LiteralPath $recordPath) {
            $secure = Get-Content -LiteralPath $recordPath -Raw | ConvertTo-SecureString
            $data = [pscredential]::new('record', $secure).GetNetworkCredential().Password | ConvertFrom-Json
            if ($data.run -ne $current.RunId -or $data.hash -ne $current.ManifestHash -or
                $data.instance -ne $status.Instance -or $data.instanceId -ne $status.CloudInstanceId -or
                [DateTimeOffset]$data.expiry -le $now) { return @{ state = 'unavailable' } }
            if ($ReadOnly) {
                $end = [DateTimeOffset]$data.expiry
                if ($expiry -lt $end) { $end = $expiry }
                return @{ state = 'ready'; username = $data.username; password = $data.password; instance = $data.instance; expiry = $end.ToString('o') }
            }
            return @{ state = 'ready' }
        }
        if (Test-Path -LiteralPath $reservation) { return @{ state = 'blocked' } }
        if ($ReadOnly -or $status.GuestPhase -notin 'ready','awaiting-authentication','awaiting-stream-test' -or $expiry -le $now.AddSeconds(60)) {
            return @{ state = 'retry' }
        }
        # Reserve before the irreversible reset. Lost or ambiguous responses cannot cause a second reset.
        $marker = [IO.File]::Open($reservation, 'CreateNew', 'Write', 'None')
        $marker.Dispose()
        $priorLogSetting = $env:CLOUDSDK_CORE_DISABLE_FILE_LOGGING
        try {
            $env:CLOUDSDK_CORE_DISABLE_FILE_LOGGING = 'true'
            $raw = & gcloud.cmd compute reset-windows-password $current.Candidate.name "--project=$($current.Manifest.project)" `
            "--zone=$($current.Candidate.zone)" --user=gamingadmin --quiet --format=json --no-log-http --verbosity=error 2>$null
            $resetExitCode = $LASTEXITCODE
        } finally { $env:CLOUDSDK_CORE_DISABLE_FILE_LOGGING = $priorLogSetting }
        if ($resetExitCode) { return @{ state = 'blocked' } }
        $generated = ($raw -join "`n") | ConvertFrom-Json
        if ($generated.username -cne 'gamingadmin' -or $generated.password -isnot [string] -or !$generated.password) {
            return @{ state = 'blocked' }
        }
        $data = @{ run = $current.RunId; hash = $current.ManifestHash; instance = $status.Instance
            instanceId = $status.CloudInstanceId; expiry = $expiry.ToString('o'); username = '.\gamingadmin'; password = $generated.password }
        $protected = ($data | ConvertTo-Json -Compress) | ConvertTo-SecureString -AsPlainText -Force | ConvertFrom-SecureString
        $tempPath = "$recordPath.tmp"
        try {
            [IO.File]::WriteAllText($tempPath, $protected)
            [IO.File]::Move($tempPath, $recordPath)
        } finally {
            if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force }
        }
        if ([DateTimeOffset]::UtcNow -ge $expiry) {
            Remove-GamingDashboardCredentials $Context.Directory
            return @{ state = 'unavailable' }
        }
        return @{ state = 'ready' }
    } catch {
        # No diagnostics here may contain gcloud output or decrypted credentials.
        return @{ state = if (Test-Path -LiteralPath $reservation) { 'blocked' } else { 'retry' } }
    } finally {
        $lease.Dispose()
    }
}
