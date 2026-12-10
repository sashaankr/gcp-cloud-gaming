#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'guest\Initialize-GamingPC.ps1') -LibraryOnly
. (Join-Path $repo 'GamingPC.Common.ps1')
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
    Runtimes = $true; SunshineService = $true; Tailscale = $false; StreamFirewall = $false; HeadlessProbe = $false }
Assert-Equal (Get-GamingReadiness $checks $false) 'ready' 'RDP-only path can be ready'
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
$rates = @(Get-GamingCost g2-standard-4 60 0 0)
Assert-Equal $rates[0].TotalUsd 1.2761 'Singapore list-price model'
Assert-Equal $rates[1].TotalUsd 1.2211 'Taiwan list-price model'
'PASS: bounded retries, readiness, telemetry validation, and cost calculations.'
