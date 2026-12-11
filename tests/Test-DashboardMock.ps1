#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../legacy/wpf-dashboard/MockSession.ps1')

function Assert-Equal($Actual, $Expected, [string]$Label) {
    if ($Actual -ne $Expected) { throw "$Label expected '$Expected', got '$Actual'." }
}

function New-Review([string]$Scenario = 'Success', [bool]$Streaming = $false) {
    $config = [pscustomobject]@{ Region = 'Singapore'; Machine = 'g2-standard-8'; Streaming = $Streaming; Minutes = 60; Scenario = $Scenario }
    Move-DashboardSession (New-DashboardSession) Review $epoch $config
}

$epoch = [datetimeoffset]::Parse('2026-12-11T10:00:00Z')
$folder = New-Item -ItemType Directory -Path ([IO.Path]::Combine([IO.Path]::GetTempPath(), [guid]::NewGuid().ToString()))
$path = Join-Path $folder.FullName 'session.json'
try {
    $s = New-Review
    $plan = $s.Plan
    Assert-Equal (Move-DashboardSession $s Tick $epoch.AddMinutes(1)).Phase Review 'Unapproved plan'
    $s = Move-DashboardSession $s Approve $epoch
    Save-DashboardSession $s $path
    $s = Read-DashboardSession $path
    Assert-Equal $s.Plan $plan 'Plan recovered'
    Assert-Equal (Move-DashboardSession $s Approve $epoch).Events.Count 2 'Duplicate approval ignored'
    Assert-Equal (Move-DashboardSession $s Review $epoch $s.Configuration).Phase Deploying 'Duplicate deployment blocked'
    $s = Move-DashboardSession $s Tick $epoch.AddSeconds(3)
    Assert-Equal $s.Phase Installing 'RDP reachable during bootstrap'
    $s = Move-DashboardSession $s Tick $epoch.AddSeconds(6)
    Assert-Equal $s.Phase Ready 'RDP ready'
    Save-DashboardSession $s $path
    $s = Read-DashboardSession $path
    Assert-Equal ([datetimeoffset]$s.Deadline) ($epoch.AddSeconds(3).AddHours(1)) 'Deadline after restart'
    $s = Move-DashboardSession $s Tick $epoch.AddHours(2)
    Assert-Equal $s.Phase Cleaning 'Expired while app was closed'
    $s = Move-DashboardSession $s Tick $epoch.AddHours(2).AddSeconds(3)
    Assert-Equal $s.Phase Clean 'Deadline cleanup verified'

    $s = Move-DashboardSession (New-Review 'Capacity failure' $true) Approve $epoch
    $s = Move-DashboardSession $s Tick $epoch.AddSeconds(3)
    Assert-Equal $s.Phase FallbackCleanup 'Capacity error gated on cleanup'
    Assert-Equal $s.Zone 'asia-southeast1-c' 'No premature fallback'
    $s = Move-DashboardSession $s Tick $epoch.AddSeconds(6)
    Assert-Equal $s.Zone 'asia-east1-b' 'Taiwan fallback'
    $s = Move-DashboardSession $s Tick $epoch.AddSeconds(9)
    $s = Move-DashboardSession $s Tick $epoch.AddSeconds(12)
    Assert-Equal $s.Phase AwaitingSetup 'Streaming setup required'
    Assert-Equal (Move-DashboardSession $s FinishSetup $epoch.AddSeconds(12)).Phase Ready 'Streaming ready'

    foreach ($scenario in 'Unexpected error','Fallback cleanup failure','Cleanup failure') {
        $s = Move-DashboardSession (New-Review $scenario) Approve $epoch
        $s = Move-DashboardSession $s Tick $epoch.AddSeconds(3)
        if ($scenario -eq 'Cleanup failure') {
            $s = Move-DashboardSession $s Stop $epoch.AddSeconds(4)
            Save-DashboardSession $s $path
            $s = Read-DashboardSession $path
        }
        $s = Move-DashboardSession $s Tick $epoch.AddSeconds(7)
        Assert-Equal $s.Phase CleanupFailed $scenario
        Assert-Equal $s.Zone 'asia-southeast1-c' 'No unsafe fallback'
        Assert-Equal (Move-DashboardSession $s Review $epoch.AddSeconds(7) $s.Configuration).Phase CleanupFailed 'Blocked with possible remaining resources'
        $s = Move-DashboardSession $s Stop $epoch.AddSeconds(7)
        Assert-Equal (Move-DashboardSession $s Tick $epoch.AddSeconds(10)).Phase Clean 'Cleanup retry verified'
    }
    'Dashboard mock lifecycle passed.'
} finally {
    Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $folder.FullName
}
