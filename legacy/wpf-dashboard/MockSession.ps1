#Requires -Version 7.0
$ErrorActionPreference = 'Stop'

function New-DashboardSession {
    [pscustomobject]@{
        Phase = 'Idle'; Configuration = $null; Plan = $null; Zone = $null
        Started = $null; Deadline = $null; Next = $null; Fallback = $false; Events = @()
    }
}

function Save-DashboardSession($Session, [string]$Path) {
    $tmp = "$Path.tmp"
    $Session | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding utf8
    [IO.File]::Move($tmp, $Path, $true)
}

function Read-DashboardSession([string]$Path) {
    if (!(Test-Path -LiteralPath $Path)) { return New-DashboardSession }
    $saved = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($saved.Phase -notin 'Idle','Review','Deploying','FallbackCleanup','Installing','AwaitingSetup','Ready','Cleaning','Clean','CleanupFailed','Failed') {
        throw 'Invalid offline session record.'
    }
    $saved
}

function Move-DashboardSession {
    param($Session, [string]$Action, [datetimeoffset]$Now = [datetimeoffset]::UtcNow, $Configuration)
    $message = $null
    if ($Action -eq 'Review' -and $Session.Phase -in 'Idle','Review','Clean','Failed') {
        $Session = New-DashboardSession
        $Session.Configuration = $Configuration
        $Session.Zone = if ($Configuration.Region -eq 'Singapore') { 'asia-southeast1-c' } else { 'asia-east1-b' }
        $Session.Plan = [guid]::NewGuid().ToString('N').Substring(0,8)
        $Session.Phase = 'Review'
        $message = 'Simulated Terraform plan generated for review.'
    } elseif ($Action -eq 'Approve' -and $Session.Phase -eq 'Review') {
        $Session.Phase = 'Deploying'
        $message = "Approved simulated plan $($Session.Plan). Requesting capacity."
    } elseif ($Action -eq 'Stop' -and $Session.Phase -in 'Installing','AwaitingSetup','Ready','CleanupFailed') {
        $Session.Phase = 'Cleaning'
        $message = 'Removing disposable resources and checking inventory.'
    } elseif ($Action -eq 'FinishSetup' -and $Session.Phase -eq 'AwaitingSetup') {
        $Session.Phase = 'Ready'
        $message = 'Simulated Tailscale enrollment, pairing and console handoff complete.'
    } elseif ($Action -eq 'Tick') {
        $due = $Session.Next -and $Now -ge [datetimeoffset]$Session.Next
        $expired = $Session.Deadline -and $Now -ge [datetimeoffset]$Session.Deadline
        if ($Session.Phase -in 'Installing','AwaitingSetup','Ready' -and $expired) {
            $Session.Phase = 'Cleaning'
            $message = 'Simulated cloud deletion deadline reached. Verifying teardown.'
        } elseif ($due) {
            switch ($Session.Phase) {
                Deploying {
                    if ($Session.Configuration.Scenario -eq 'Unexpected error') {
                        $Session.Phase = 'CleanupFailed'
                        $message = 'Unexpected deployment error. Apply stopped. Review cleanup before starting again.'
                    } elseif ($Session.Configuration.Scenario -in 'Capacity failure','Fallback cleanup failure' -and !$Session.Fallback) {
                        $Session.Phase = 'FallbackCleanup'
                        $message = 'Capacity failure confirmed. Checking failed attempt cleanup before fallback.'
                    } else {
                        $Session.Phase = 'Installing'
                        $Session.Started = $Now.ToString('o')
                        $Session.Deadline = $Now.AddMinutes($Session.Configuration.Minutes).ToString('o')
                        $message = 'VM running. IAP RDP available. Windows bootstrap in progress.'
                    }
                }
                FallbackCleanup {
                    if ($Session.Configuration.Scenario -eq 'Fallback cleanup failure') {
                        $Session.Phase = 'CleanupFailed'
                        $message = 'Failed attempt cleanup could not be verified. Fallback stopped.'
                    } else {
                        $Session.Fallback = $true
                        $Session.Zone = if ($Session.Zone -eq 'asia-southeast1-c') { 'asia-east1-b' } else { 'asia-southeast1-c' }
                        $Session.Phase = 'Deploying'
                        $message = "Failed attempt cleanup verified. Trying $($Session.Zone)."
                    }
                }
                Installing {
                    $Session.Phase = if ($Session.Configuration.Streaming) { 'AwaitingSetup' } else { 'Ready' }
                    $message = 'GPU, graphics license, launcher and audio service checks passed.'
                }
                Cleaning {
                    if ($Session.Configuration.Scenario -eq 'Cleanup failure' -and $Session.Events -notcontains 'Cleanup incomplete. Retry verification before starting a new session.') {
                        $Session.Phase = 'CleanupFailed'
                        $message = 'Cleanup incomplete. Retry verification before starting a new session.'
                    } else {
                        $Session.Phase = 'Clean'
                        $message = 'Verified disposable resource removal and empty session state.'
                    }
                }
            }
        }
    }
    if ($message) {
        $Session.Events = @($Session.Events) + $message
        $Session.Next = if ($Session.Phase -in 'Deploying','FallbackCleanup','Installing','Cleaning') { $Now.AddSeconds(3).ToString('o') }
    }
    $Session
}

function Get-DashboardEstimate($Configuration, [string]$Zone, [double]$Minutes) {
    # Fixed demonstration inputs. Production must read the existing cost helper.
    $hourly = if ($Configuration.Machine -eq 'g2-standard-8') { 1.90 } else { 1.35 }
    if ($Zone -eq 'asia-east1-b') { $hourly += 0.15 }
    [math]::Round($hourly * [math]::Max(0, $Minutes) / 60, 2)
}
