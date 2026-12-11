#Requires -Version 7.0
. (Join-Path $PSScriptRoot 'GamingPC.Runtime.ps1')
. (Join-Path $PSScriptRoot 'GamingPC.Disk.ps1')
$GamingStateRoot = Join-Path (Get-GamingRuntimeRoot) 'sessions'
$GamingRunner = Join-Path $PSScriptRoot 'Invoke-StandardT4Fallback.ps1'

function Get-GamingContext([string]$RunId, [switch]$ActiveOnly) {
    $directories = if ($RunId) { @(Get-Item -LiteralPath (Join-Path $GamingStateRoot $RunId)) } else {
        @(Get-ChildItem -LiteralPath $GamingStateRoot -Directory -ErrorAction SilentlyContinue |
            Sort-Object CreationTimeUtc -Descending)
    }
    foreach ($directory in $directories) {
        if ($directory.Name -notmatch '^[0-9a-f]{8}$') { continue }
        $manifestPath = Join-Path $directory.FullName 'manifest.json'
        if (!(Test-Path -LiteralPath $manifestPath)) { continue }
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        if ($manifest.profile -ne 'Gaming') { continue }
        $journal = Join-Path $directory.FullName 'execution.log'
        $entry = if (Test-Path -LiteralPath $journal) { Get-Content -LiteralPath $journal -Tail 1 }
        $phase = 'PLAN_READY'
        $candidate = $null
        $started = $null
        if ($entry -match ' (?<phase>START|WINNER|CLEAN|SESSION_CLEAN) (?<zone>\S+) (?<name>\S+)(?: (?<start>\S+))?$') {
            $phase = $Matches.phase
            $zone = $Matches.zone
            $name = $Matches.name
            if ($Matches.start) { $started = [DateTimeOffset]::Parse($Matches.start) }
            $candidate = $manifest.candidates | Where-Object { $_.zone -eq $zone -and $_.name -eq $name }
            if (!$candidate) { throw 'Journal entry does not match the saved manifest.' }
        }
        if ($ActiveOnly -and $phase -notin 'START','WINNER') { continue }
        return [pscustomobject]@{
            RunId = $directory.Name; Directory = $directory.FullName; Manifest = $manifest
            ManifestHash = (Get-FileHash -LiteralPath $manifestPath).Hash
            Phase = $phase; Candidate = $candidate; Started = $started
        }
    }
    throw 'No matching gaming session or saved plan was found.'
}

function Read-GamingGuestStatus($Response, [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow) {
    $raw = $Response.variableValue
    if (!$raw) {
        $items = if ($Response.queryValue) { $Response.queryValue.items } else { $Response }
        $raw = ($items | Where-Object { $_.namespace -eq 'gaming' -and $_.key -eq 'status' } | Select-Object -First 1).value
    }
    if (!$raw) { return }
    $guest = $raw | ConvertFrom-Json -ErrorAction Stop
    $allowed = 'installing','rebooting','verifying','awaiting-authentication','awaiting-stream-test','ready','failed'
    if ($guest.version -ne 1 -or $guest.phase -notin $allowed -or $guest.step -notmatch '^[a-z][a-z0-9-]{0,63}$') {
        throw 'Unexpected guest status format.'
    }
    $updated = [DateTimeOffset]$guest.updatedUtc
    if (($Now - $updated).TotalMinutes -gt 4 -and $guest.phase -in 'ready','awaiting-authentication','awaiting-stream-test','verifying') {
        $guest.phase = 'telemetry-stale'
    }
    return $guest
}

function Get-GamingStartupExit([string[]]$Lines, [DateTimeOffset]$NotBefore) {
    $pattern = '(?<time>\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z).{0,512}?\bScript "windows-startup-script-ps1" failed with error: exit status (?<code>[1-9]\d*)\b'
    $last = $null
    foreach ($line in $Lines) {
        foreach ($event in [regex]::Matches($line, $pattern, 'IgnoreCase')) {
            $at = [DateTimeOffset]::Parse($event.Groups['time'].Value)
            if ($at -ge $NotBefore -and (!$last -or $at -ge $last.At)) {
                $last = [pscustomobject]@{ At = $at; ExitCode = [int]$event.Groups['code'].Value }
            }
        }
    }
    return $last
}

function Get-GamingStatus($Context) {
    $result = [ordered]@{
        RunId = $Context.RunId; Zone = $Context.Candidate.zone; Instance = $Context.Candidate.name
        Infrastructure = $Context.Phase; GuestPhase = 'not-reported'; Step = ''; Checks = $null; TailscaleIPv4 = ''
        ScheduledEndUtc = $null; CloudInstanceId = $null; CloudStartedUtc = $null; CloudDeletionUtc = $null; StartupExitCode = $null
    }
    if ($Context.Manifest.gameDisk) {
        $disk = $Context.Manifest.gameDisk
        $result.RetainedGameDisk = Get-GamingDiskNotice $disk.name $disk.id
    }
    if ($Context.Phase -ne 'WINNER') { return [pscustomobject]$result }
    $result.ScheduledEndUtc = $Context.Started.AddMinutes($Context.Manifest.sessionMinutes).ToUniversalTime().ToString('o')
    $scope = @("--project=$($Context.Manifest.project)", "--zone=$($Context.Candidate.zone)", '--format=json')
    $raw = & gcloud.cmd compute instances describe $Context.Candidate.name @scope 2>&1
    if ($LASTEXITCODE) {
        $result.Infrastructure = if (($raw -join ' ') -match 'not found|was not found|could not fetch resource.*instances/') {
            'VM_ABSENT_CLEANUP_PENDING'
        } else { 'QUERY_FAILED' }
        return [pscustomobject]$result
    }
    $instance = ($raw -join [Environment]::NewLine) | ConvertFrom-Json
    $result.Infrastructure = $instance.status
    if ([string]$instance.id -match '^\d+$') { $result.CloudInstanceId = [string]$instance.id }
    if ($instance.lastStartTimestamp) { $result.CloudStartedUtc = ([DateTimeOffset]$instance.lastStartTimestamp).ToUniversalTime().ToString('o') }
    if ($instance.scheduling.instanceTerminationAction -eq 'DELETE') {
        $deadline = $instance.resourceStatus.scheduling.terminationTimestamp
        if (!$deadline) { $deadline = $instance.scheduling.terminationTime }
        if ($deadline) { $result.CloudDeletionUtc = ([DateTimeOffset]$deadline).ToUniversalTime().ToString('o') }
    }
    if ($instance.status -ne 'RUNNING') { return [pscustomobject]$result }
    $guest = $null
    $attrs = & gcloud.cmd compute instances get-guest-attributes $Context.Candidate.name @scope '--query-path=gaming/status' 2>&1
    if (!$LASTEXITCODE) {
        try {
            $guest = Read-GamingGuestStatus (($attrs -join [Environment]::NewLine) | ConvertFrom-Json)
            if ($guest) {
                $result.GuestPhase = $guest.phase
                $result.Step = $guest.step
                $result.Checks = $guest.checks
                $result.TailscaleIPv4 = $guest.tailscaleIPv4
            }
        } catch { $result.GuestPhase = 'telemetry-invalid' }
    } elseif (($attrs -join ' ') -notmatch 'not found|does not exist|no guest attribute') {
        $result.GuestPhase = 'telemetry-unavailable'
    }
    if ($result.GuestPhase -in 'not-reported','installing','rebooting','verifying','telemetry-stale','telemetry-unavailable','telemetry-invalid') {
        # A terminating error can prevent the guest from publishing its own failure status.
        # Read serial output using the operator's IAM; interactive serial-console access stays disabled.
        $notBefore = $Context.Started
        # The scheduled poll can emit a fresh heartbeat after its startup process crashed.
        # Only a new bootstrap invocation, not the heartbeat, supersedes an earlier runner failure.
        if ($guest.bootstrapStartedUtc) {
            try {
                $bootstrapStart = [DateTimeOffset]$guest.bootstrapStartedUtc
                if ($bootstrapStart -gt $notBefore) { $notBefore = $bootstrapStart }
            } catch { Write-Verbose 'Unrecognized guest bootstrap timestamp.' }
        }
        $serial = & gcloud.cmd compute instances get-serial-port-output $Context.Candidate.name "--project=$($Context.Manifest.project)" "--zone=$($Context.Candidate.zone)" '--port=1' 2>$null
        if (!$LASTEXITCODE) {
            $failure = Get-GamingStartupExit $serial $notBefore
            if ($failure) {
                $result.GuestPhase = 'failed'
                $result.Step = 'metadata-startup-script-exit'
                $result.StartupExitCode = $failure.ExitCode
            }
        }
    }
    return [pscustomobject]$result
}

function Get-GamingCost([string]$Machine, [int]$Minutes, [double]$BitrateMbps, [double]$EgressUsdPerGiB) {
    $pricing = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'GamingRates.json') -Raw | ConvertFrom-Json -AsHashtable
    $hours = $Minutes / 60.0
    foreach ($region in $pricing.regions.GetEnumerator()) {
        $compute = if ($Machine -eq 'g2-standard-8') { $region.Value.large } else { $region.Value.small }
        $windows = if ($Machine -eq 'g2-standard-8') { $pricing.windowsLargeHourly } else { $pricing.windowsSmallHourly }
        $disk = $pricing.bootDiskGiB * $region.Value.diskPerGiBMonth / $pricing.hoursPerMonth * $hours
        $transfer = $BitrateMbps * 1000000 / 8 * 60 * $Minutes / [Math]::Pow(1024, 3)
        [pscustomobject]@{
            Region = $region.Key; VmAndLicensesUsd = [Math]::Round(($compute + $windows + $pricing.workstationAndIPv4Hourly) * $hours, 4)
            DiskUsd = [Math]::Round($disk, 4); EgressGiB = [Math]::Round($transfer, 2)
            EgressUsd = [Math]::Round($transfer * $EgressUsdPerGiB, 4)
            TotalUsd = [Math]::Round(($compute + $windows + $pricing.workstationAndIPv4Hourly) * $hours + $disk + $transfer * $EgressUsdPerGiB, 4)
        }
    }
}

function Get-GamingMoonlightArguments([string]$Ip, [string]$Resolution, [int]$Fps, [int]$BitrateMbps) {
    if ($Resolution -notmatch '^(?:[1-9]\d{2,3})x(?:[1-9]\d{2,3})$' -or
        $Fps -lt 10 -or $Fps -gt 240 -or $BitrateMbps -lt 1 -or $BitrateMbps -gt 150) {
        throw 'Invalid Moonlight stream settings.'
    }
    '--resolution', $Resolution, '--fps', "$Fps", '--bitrate', "$($BitrateMbps * 1000)",
        '--game-optimization', 'stream', $Ip, 'Desktop'
}

function Test-GamingMoonlightLaunch($Status) {
    return $Status.GuestPhase -eq 'ready' -or
        ($Status.GuestPhase -eq 'awaiting-stream-test' -and
            $Status.Checks.ConsoleSession -and $Status.Checks.StreamFirewall)
}
function Get-GamingVmEnded($Context) {
    $name = $Context.Candidate.name
    $zone = $Context.Candidate.zone
    $project = $Context.Manifest.project
    if ($name -cnotmatch '^gcp-cloud-gaming-f[a-f0-9]{8}-[1-9]$') { return }
    try {
        $raw = & gcloud.cmd compute operations list "--project=$project" --limit=100 '--sort-by=~insertTime' '--format=json(operationType,status,targetLink,endTime,error)' 2>$null
        if ($LASTEXITCODE) { return }
        $target = "/projects/$project/zones/$zone/instances/$name"
        $operation = ($raw -join "`n" | ConvertFrom-Json) | Where-Object {
            $_.operationType -eq 'delete' -and $_.status -eq 'DONE' -and !$_.error.errors.Count -and $_.endTime -and
            $_.targetLink -and $_.targetLink.EndsWith($target, [StringComparison]::Ordinal)
        } | Sort-Object endTime -Descending | Select-Object -First 1
        if ($operation) { ([DateTimeOffset]$operation.endTime).ToUniversalTime().ToString('o') }
    } catch { }
}
