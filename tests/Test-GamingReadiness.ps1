#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'powershell/guest\Initialize-GamingPC.ps1') -LibraryOnly
. (Join-Path $repo 'powershell/GamingPC.Common.ps1')
function Assert-Equal($Actual, $Expected, [string]$Message) {
    if ($Actual -cne $Expected) { throw "$Message. Expected '$Expected', got '$Actual'." }
}
$script:attempts = 0
$result = Invoke-Retry -DelaySeconds 0 {
    $script:attempts++
    if ($script:attempts -lt 3) { throw 'Transient fixture error' }
    'ok'
}
Assert-Equal $result 'ok' 'Transient install errors should be retried'
Assert-Equal $attempts 3 'Transient retry count'
$script:attempts = 0
$failed = $false
try { Invoke-Retry -DelaySeconds 0 { $script:attempts++; throw 'Permanent fixture error' } }
catch { $failed = $true }
Assert-Equal $failed $true 'Permanent failure must surface'
Assert-Equal $attempts 3 'Permanent retry count must be bounded'

$checks = @{ L4 = $true; Driver = $true; WDDM = $true; VwsLicensed = $true; Epic = $true; RdpPolicies = $true
    AudioServices = $true; Runtimes = $true; SunshineService = $true; Tailscale = $false; StreamFirewall = $false; HeadlessProbe = $false }
Assert-Equal (Get-GamingReadiness $checks $false) 'ready' 'RDP-only path can be ready'
$checks.AudioServices = $false
Assert-Equal (Get-GamingReadiness $checks $false) 'verifying' 'Stopped audio blocks readiness'
$checks.AudioServices = $true
$checks.VwsLicensed = $false
Assert-Equal (Get-GamingReadiness $checks $true) 'verifying' 'Unlicensed GPU cannot be ready'
$checks.VwsLicensed = $true
Assert-Equal (Get-GamingReadiness $checks $true) 'awaiting-authentication' 'Needs interactive Tailscale login'
$checks.Tailscale = $true
$checks.StreamFirewall = $true
Assert-Equal (Get-GamingReadiness $checks $true) 'awaiting-stream-test' 'Unproven display capture is distinct from readiness'
$checks.HeadlessProbe = $true
Assert-Equal (Get-GamingReadiness $checks $true) 'ready' 'Authenticated streaming path passes its readiness checks'

$now = [DateTimeOffset]::Parse('2026-12-10T10:00:00Z')
$payload = @{ version = 1; updatedUtc = '2026-12-10T09:59:30Z'; phase = 'ready'; step = 'readiness' } | ConvertTo-Json -Compress
$api = @{ queryValue = @{ items = @(@{ namespace = 'gaming'; key = 'status'; value = $payload }) } }
Assert-Equal (Read-GamingGuestStatus $api $now).phase 'ready' 'Fresh guest attribute'
Assert-Equal (Read-GamingGuestStatus $api ($now.AddMinutes(6))).phase 'telemetry-stale' 'Stale guest readiness'
$failed = $false
try { Read-GamingGuestStatus @{variableValue='{"version":1,"phase":"unknown"}'} $now }
catch { $failed = $true }
Assert-Equal $failed $true 'Reject unsolicited guest status values'
$launchStatus = @{ GuestPhase = 'awaiting-stream-test'; Checks = @{ ConsoleSession = $false; StreamFirewall = $true } }
Assert-Equal (Test-GamingMoonlightLaunch $launchStatus) $false 'Launch must wait for console handoff'
$launchStatus.Checks.ConsoleSession = $true
Assert-Equal (Test-GamingMoonlightLaunch $launchStatus) $true 'Explicit launch can perform the pending stream test'
$launchStatus.Checks.StreamFirewall = $false
Assert-Equal (Test-GamingMoonlightLaunch $launchStatus) $false 'Launch must wait for the private stream firewall'
$launchStatus.GuestPhase = 'telemetry-stale'
$launchStatus.Checks.StreamFirewall = $true
Assert-Equal (Test-GamingMoonlightLaunch $launchStatus) $false 'Launch requires fresh readiness'
$moonlight = Get-GamingMoonlightArguments '100.64.1.2' '1920x1080' 60 20
Assert-Equal ($moonlight -join ' ') '--resolution 1920x1080 --fps 60 --bitrate 20000 --game-optimization stream 100.64.1.2 Desktop' 'Moonlight stream arguments'
$rates = @(Get-GamingCost g2-standard-4 60 0 0)
Assert-Equal $rates[0].TotalUsd 1.2761 'Singapore list-price model'
Assert-Equal $rates[1].TotalUsd 1.2211 'Taiwan list-price model'
$env:GAMING_BOOTSTRAP_TEST_PATH = Join-Path $repo 'powershell/guest\Initialize-GamingPC.ps1'
try {
    & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command {
        $ErrorActionPreference = 'Stop'
        . $env:GAMING_BOOTSTRAP_TEST_PATH -LibraryOnly
        if ($PSVersionTable.PSVersion.ToString() -notlike '5.1.*') { throw 'Expected Windows PowerShell 5.1.' }
        & {
            $services = @{
                AudioEndpointBuilder = [pscustomobject]@{ StartType = 'Disabled'; Status = 'Stopped' }
                Audiosrv = [pscustomobject]@{ StartType = 'Disabled'; Status = 'Stopped' }
            }
            $calls = New-Object 'System.Collections.Generic.List[string]'
            function Get-Service { [CmdletBinding()] param($Name) $services[$Name] }
            function Set-Service {
                [CmdletBinding()] param($Name, $StartupType)
                $calls.Add("configure:$Name")
                $services[$Name].StartType = $StartupType
            }
            function Start-Service {
                [CmdletBinding()] param($Name)
                $calls.Add("start:$Name")
                $services[$Name].Status = 'Running'
            }
            if (Test-GamingAudioServices) { throw 'Disabled audio passed readiness.' }
            Enable-GamingAudioServices
            if (($calls -join ',') -ne 'configure:AudioEndpointBuilder,start:AudioEndpointBuilder,configure:Audiosrv,start:Audiosrv') {
                throw 'Audio services were not enabled and started in dependency order.'
            }
            Enable-GamingAudioServices
            if ($calls.Count -ne 4 -or !(Test-GamingAudioServices)) { throw 'Repeated audio setup changed healthy services.' }
            $services.Audiosrv.Status = 'Stopped'
            if (Test-GamingAudioServices) { throw 'Audio stopped after reboot passed readiness.' }
            $services.Audiosrv.Status = 'Running'
            $services.AudioEndpointBuilder.StartType = 'Manual'
            if (Test-GamingAudioServices) { throw 'Non-automatic endpoint builder passed readiness.' }
        }
        if (Test-GamingConsoleSession { cmd.exe /c 'echo No User exists for * 1>&2 & exit /b 1' }) {
            throw 'No signed-in user passed the console check.'
        }
        if (Test-GamingConsoleSession { cmd.exe /c 'echo gamer rdp-tcp#0 2 Active' }) {
            throw 'An active RDP session passed the console check.'
        }
        if (!(Test-GamingConsoleSession { cmd.exe /c 'echo gamer console 2 Active' })) {
            throw 'An active console session failed the console check.'
        }
        & {
            $audioState = 1
            $audioName = 'Speakers'
            function Get-ChildItem { [CmdletBinding()] param($LiteralPath) [pscustomobject]@{ PSPath = 'HKLM:\fixture' } }
            function Get-ItemPropertyValue { [CmdletBinding()] param($LiteralPath, $Name) $audioState }
            function Get-ItemProperty { [CmdletBinding()] param($LiteralPath) @{ '{a45c254e-df1c-4efd-8020-67d146a850e0},14' = $audioName } }
            if (!(Test-GamingRenderEndpoint)) { throw 'Active speakers were not detected.' }
            $audioName = 'Remote Audio'
            if (Test-GamingRenderEndpoint) { throw 'RDP audio passed the console endpoint check.' }
            $audioName = 'Speakers'
            $audioState = 4
            if (Test-GamingRenderEndpoint) { throw 'Unavailable speakers passed the endpoint check.' }
        }
        'PASS: Windows PowerShell 5.1 handled native stderr and distinguished RDP from console.'
        'PASS: Windows PowerShell 5.1 ran audio configuration, idempotency, and readiness checks with simulated services.'
        . (Join-Path (Split-Path -Parent $env:GAMING_BOOTSTRAP_TEST_PATH) 'Complete-GamingStreaming.ps1') -LibraryOnly
        & {
            Remove-Item Env:SESSIONNAME -ErrorAction SilentlyContinue
            if (!(Test-GamingRdpHandoffSession 2 { cmd.exe /c 'echo ^>rdp-tcp#0 gamingadmin 2 Active' })) {
                throw 'Handoff rejected the current active RDP session when SESSIONNAME was absent.'
            }
            if (Test-GamingRdpHandoffSession 2 { cmd.exe /c 'echo rdp-tcp#0 gamingadmin 12 Active' }) {
                throw 'Handoff accepted a different active RDP session.'
            }
            if (Test-GamingRdpHandoffSession 2 { cmd.exe /c 'echo rdp-tcp#0 gamingadmin 2 Disc' }) {
                throw 'Handoff accepted a disconnected RDP session.'
            }
            if (Test-GamingRdpHandoffSession 2 { cmd.exe /c 'echo console gamingadmin 2 Active' }) {
                throw 'Handoff accepted an existing console session.'
            }
            if (Test-GamingRdpHandoffSession 0 { throw 'Must reject session zero before querying.' }) {
                throw 'Handoff accepted a service session.'
            }
            if (Test-GamingRdpHandoffSession 2 { cmd.exe /c 'echo Access denied 1>&2 & exit /b 1' }) {
                throw 'Handoff accepted a failed session query.'
            }
        }
        'PASS: Windows PowerShell 5.1 handoff validates the current active RDP session ID without SESSIONNAME.'
        $ProgressPreference = 'SilentlyContinue'
        $path = Join-Path ([IO.Path]::GetTempPath()) ("cloud-gaming-state-{0}.json" -f [guid]::NewGuid())
        try {
            for ($sequence = 1; $sequence -le 3; $sequence++) {
                Write-GamingInstallState $path @{ sequence = $sequence }
                $saved = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
                if ($saved.sequence -ne $sequence) { throw 'State did not preserve the latest update.' }
            }
            $previous = Get-Content -LiteralPath "$path.previous" -Raw | ConvertFrom-Json
            if ($previous.sequence -ne 2 -or (Test-Path -LiteralPath "$path.new")) { throw 'State replacement backup is invalid.' }
            $oldBoot = '2026-12-10T10:00:00Z'
            $booted = '2026-12-10T10:03:00Z'
            $legacy = @{ attempts = @{ 'nvidia-grid' = 1 }; completed = @('rdp-policies'); boot = ''; finished = $false; stage = 'nvidia-grid'; failed = $false; streaming = $false }
            Write-GamingInstallState $path $legacy
            $pending = Read-GamingInstallState $path
            if ($pending.attempts['nvidia-grid'] -ne 1 -or $pending.completed -notcontains 'rdp-policies' -or
                (Get-GamingBootAction $pending $oldBoot $false) -ne 'install' -or
                (Get-GamingBootAction $pending $oldBoot $true) -ne 'report-installing') {
                throw 'Legacy state did not resume from its original stage.'
            }
            $pending.finished = $true
            $pending.boot = $oldBoot
            Write-GamingInstallState $path $pending
            $resume = Read-GamingInstallState $path
            if ((Get-GamingBootAction $resume $oldBoot $false) -ne 'request-reboot') {
                throw 'A crash before reboot request was not recoverable.'
            }
            Request-GamingReboot $path $resume {
                $onDisk = Read-GamingInstallState $path
                if ($onDisk.rebootRequests -ne 1 -or !$onDisk.rebootRequestedUtc) { throw 'Reboot was attempted before persistence.' }
            }
            $afterRequest = Read-GamingInstallState $path
            if ((Get-GamingBootAction $afterRequest $oldBoot $true) -ne 'wait-for-reboot' -or
                (Get-GamingBootAction $afterRequest $booted $false) -ne 'verify' -or
                $afterRequest.completed -notcontains 'rdp-policies') {
                throw 'Reboot recovery did not preserve completed stages or advance to verification.'
            }
            $later = [DateTimeOffset]::UtcNow.AddMinutes(3)
            if ((Get-GamingBootAction $afterRequest $oldBoot $false $later) -ne 'request-reboot') {
                throw 'Failed reboot should have one bounded recovery attempt.'
            }
            Request-GamingReboot $path $afterRequest { }
            $exhausted = Read-GamingInstallState $path
            if ((Get-GamingBootAction $exhausted $oldBoot $false $later) -ne 'reboot-failed') {
                throw 'Reboot requests did not stop at their configured bound.'
            }
            'PASS: Windows PowerShell 5.1 ran state creation, atomic replacements, and persisted reboot recovery.'
        } finally {
            foreach ($file in $path,"$path.previous","$path.new") {
                if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
            }
        }
        exit 0
    }
    if ($LASTEXITCODE) { throw 'Windows PowerShell bootstrap tests failed.' }
} finally { Remove-Item Env:GAMING_BOOTSTRAP_TEST_PATH }
$log = @(
    '2026-12-10T13:11:00.113Z [WARNING]: Script "windows-startup-script-ps1" failed with error: exit status 9'
    '2026-12-10T13:18:52.8149Z [WARNING]: Script "windows-startup-script-ps1" failed with error: exit status 1'
    '2026-12-10T13:20:52Z [WARNING]: Script "unrelated" failed with error: exit status 2'
)
Assert-Equal (Get-GamingStartupExit $log ([DateTimeOffset]::Parse('2026-12-10T13:15:00Z'))).ExitCode 1 'Detect recent Windows startup exit'
Assert-Equal (Get-GamingStartupExit $log ([DateTimeOffset]::Parse('2026-12-10T13:19:00Z'))) $null 'Ignore failures predating newer readiness'
# Exercise the actual status command with a fresh legacy heartbeat and an older runner failure.
$fixture = @{ version = 1; updatedUtc = [DateTimeOffset]::UtcNow.ToString("o"); phase = 'installing'; step = 'initializing' }
function gcloud.cmd {
    $global:LASTEXITCODE = 0
    switch ($args[2]) {
        'describe' { '{"status":"RUNNING"}' }
        'get-guest-attributes' { @{ variableValue = ($fixture | ConvertTo-Json -Compress) } | ConvertTo-Json -Compress }
        'get-serial-port-output' { $log }
        default { throw 'Unexpected cloud call in local fixture.' }
    }
}
$context = [pscustomobject]@{
    Phase = 'WINNER'; RunId = '1234abcd'; Started = [DateTimeOffset]::Parse('2026-12-10T13:16:33Z')
    Candidate = @{name='test-instance'; zone='asia-southeast1-c'}
    Manifest = @{project='test-project'; sessionMinutes=60}
}
$failedGuest = Get-GamingStatus $context
Assert-Equal $failedGuest.GuestPhase 'failed' 'A polling heartbeat must not hide a startup runner failure'
Assert-Equal $failedGuest.StartupExitCode 1 'Startup runner exit code must reach status'
$fixture.bootstrapStartedUtc = '2026-12-10T13:22:00Z'
Assert-Equal (Get-GamingStatus $context).GuestPhase 'installing' 'A new bootstrap invocation supersedes its previous failure'
$fixture.phase = 'verifying'
$fixture.step = 'readiness'
$fixture.checks = @{ AudioServices = $false }
$audioStatus = Get-GamingStatus $context
Assert-Equal $audioStatus.GuestPhase 'verifying' 'Controller must report pending audio readiness'
Assert-Equal $audioStatus.Checks.AudioServices $false 'Controller must expose failed audio check'
$fixture.phase = 'ready'
$fixture.checks.AudioServices = $true
$audioStatus = Get-GamingStatus $context
Assert-Equal $audioStatus.GuestPhase 'ready' 'Controller must report guest readiness after audio passes'
Assert-Equal $audioStatus.Checks.AudioServices $true 'Controller must expose successful audio check'
'PASS: bounded retries, readiness, live-status failure handling fixtures, telemetry validation, and costs.'

function gcloud.cmd {
    $global:LASTEXITCODE = 0
    @(
      @{ operationType='delete'; status='DONE'; endTime='2026-12-11T14:47:28Z'; targetLink='https://www.googleapis.com/compute/v1/projects/mock-project/zones/asia-southeast1-c/instances/gcp-cloud-gaming-f1234abcd-1' }
      @{ operationType='delete'; status='DONE'; endTime='2026-12-11T14:48:00Z'; targetLink='https://www.googleapis.com/compute/v1/projects/mock-project/zones/asia-east1-b/instances/gcp-cloud-gaming-f1234abcd-1' }
      @{ operationType='delete'; status='PENDING'; endTime='2026-12-11T14:49:00Z'; targetLink='https://www.googleapis.com/compute/v1/projects/mock-project/zones/asia-southeast1-c/instances/gcp-cloud-gaming-f1234abcd-1' }
    ) | ConvertTo-Json -Depth 5
}
$endedContext = @{ Manifest = @{ project = 'mock-project' }; Candidate = @{ name = 'gcp-cloud-gaming-f1234abcd-1'; zone = 'asia-southeast1-c' } }
if (([DateTimeOffset](Get-GamingVmEnded $endedContext)) -ne [DateTimeOffset]::Parse('2026-12-11T14:47:28Z')) {
    throw 'VM end lookup did not isolate the exact candidate and successful delete operation.'
}
'PASS: observed VM deletion excludes unrelated and pending operations.'
