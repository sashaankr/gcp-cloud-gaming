#Requires -Version 7.0
param([switch]$SmokeTest)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'MockSession.ps1')
Add-Type -AssemblyName PresentationFramework
[xml]$layout = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Dashboard.xaml') -Raw
$window = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($layout))
$ui = @{}
foreach ($name in 'Machine','Region','Minutes','Mode','Scenario','Review','Approve','Stop','Connect','Moonlight','FinishSetup','Phase','Details','Plan','Activity','Clock','Warning') {
    $ui[$name] = $window.FindName($name)
    if (!$ui[$name]) { throw "Missing dashboard control $name." }
}


$guard = [Threading.Mutex]::new($false, 'Local\GcpCloudGamingOfflineDashboard')
try {
    try { $owned = $guard.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
    if (!$owned) { throw 'The offline dashboard is already open.' }
    $stateDir = if ($SmokeTest) {
        Join-Path ([IO.Path]::GetTempPath()) ("gaming-dashboard-" + [guid]::NewGuid().ToString('N'))
    } else {
        Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'GcpCloudGamingDashboard'
    }
    New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
    $statePath = Join-Path $stateDir 'offline-session-v1.json'
    $script:session = Read-DashboardSession $statePath
    if ($script:session.Configuration) {
        $savedConfig = $script:session.Configuration
        $ui.Machine.SelectedIndex = [int]($savedConfig.Machine -eq 'g2-standard-8')
        $ui.Region.SelectedIndex = [int]($savedConfig.Region -eq 'Taiwan')
        $ui.Minutes.Text = $savedConfig.Minutes
        $ui.Mode.SelectedIndex = [int]$savedConfig.Streaming
        $scenarios = @($ui.Scenario.Items | ForEach-Object Content)
        $ui.Scenario.SelectedIndex = [array]::IndexOf($scenarios, $savedConfig.Scenario)
    }

    function Render-Dashboard {
        $s = $script:session
        $active = $s.Phase -in 'Installing','AwaitingSetup','Ready'
        $ui.Phase.Text = switch ($s.Phase) {
            FallbackCleanup { 'Verifying failed attempt cleanup' }
            AwaitingSetup { 'Awaiting interactive streaming setup' }
            CleanupFailed { 'Cleanup needs attention' }
            Clean { 'Cleanup verified' }
            Review { 'Plan awaiting approval' }
            default { $s.Phase }
        }
        $ui.Warning.Text = if ($s.Phase -eq 'CleanupFailed') { 'New deployments are blocked until cleanup succeeds.' }
        $ui.Details.Text = if ($s.Plan) {
            "$($s.Zone)  •  $($s.Configuration.Machine)  •  Run $($s.Plan)"
        }
        $ui.Clock.Text = 'Deadline pending'
        if ($s.Deadline -and $s.Phase -ne 'Clean') {
            $now = [datetimeoffset]::UtcNow
            $end = [datetimeoffset]$s.Deadline
            $remaining = $end - $now
            if ($remaining.Ticks -lt 0) { $remaining = [timespan]::Zero }
            $elapsed = [math]::Clamp(($now - [datetimeoffset]$s.Started).TotalMinutes, 0, [double]$s.Configuration.Minutes)
            $cost = Get-DashboardEstimate $s.Configuration $s.Zone $elapsed
            $ui.Clock.Text = ('{0:hh\:mm\:ss} left  •  ${1:F2} simulated accrual' -f $remaining, $cost)
        }
        $ui.Plan.Text = if ($s.Plan) {
            $primary = if ($s.Configuration.Region -eq 'Singapore') { 'asia-southeast1-c' } else { 'asia-east1-b' }
            $alternate = if ($primary -eq 'asia-southeast1-c') { 'asia-east1-b' } else { 'asia-southeast1-c' }
            $primaryCost = Get-DashboardEstimate $s.Configuration $primary $s.Configuration.Minutes
            $alternateCost = Get-DashboardEstimate $s.Configuration $alternate $s.Configuration.Minutes
            $mode = if ($s.Configuration.Streaming) { 'RDP + Moonlight' } else { 'RDP only' }
            "Simulated plan $($s.Plan) · $($s.Configuration.Machine) · $mode · $($s.Configuration.Minutes) min`n" +
            ('{0} ${1:F2} → {2} ${3:F2} (illustrative USD for full session)' -f $primary,$primaryCost,$alternate,$alternateCost) +
            "`nPer zone · 5 to add, 0 to change, 0 to destroy`nVM and boot disk, VPC, subnet, firewall and IAP grant."
        } else { 'Choose a configuration to generate a simulated plan.' }
        $ui.Activity.ItemsSource = @($s.Events)
        $ui.Review.IsEnabled = $s.Phase -in 'Idle','Review','Clean','Failed'
        $ui.Approve.IsEnabled = $s.Phase -eq 'Review'
        $ui.Stop.IsEnabled = $active -or $s.Phase -eq 'CleanupFailed'
        $ui.Stop.Content = if ($s.Phase -eq 'CleanupFailed') { 'Retry cleanup' } else { 'Stop and clean up' }
        $ui.Connect.IsEnabled = $active
        $ui.FinishSetup.IsEnabled = $s.Phase -eq 'AwaitingSetup'
        $ui.Moonlight.IsEnabled = $s.Phase -eq 'Ready' -and $s.Configuration.Streaming
    }

    function Send-DashboardAction([string]$Action, $Configuration) {
        try {
            $candidate = [pscustomobject]($script:session | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
            $updated = Move-DashboardSession $candidate $Action -Configuration $Configuration
            if ($updated.Phase -ne $script:session.Phase -or $updated.Plan -ne $script:session.Plan) {
                Save-DashboardSession $updated $statePath
                $script:session = $updated
            }
            Render-Dashboard
        } catch {
            $timer.Stop()
            foreach ($button in 'Review','Approve','Stop','Connect','Moonlight','FinishSetup') { $ui[$button].IsEnabled = $false }
            $ui.Warning.Text = 'Unable to update offline session state. Reopen the dashboard to recover.'
        }
    }

    $ui.Review.Add_Click({
        $minutes = 0
        if (![int]::TryParse($ui.Minutes.Text, [ref]$minutes) -or $minutes -lt 15 -or $minutes -gt 480) {
            $ui.Warning.Text = 'Enter a duration from 15 through 480 minutes.'
            return
        }
        Send-DashboardAction Review ([pscustomobject]@{
            Machine = $ui.Machine.Text; Region = $ui.Region.Text; Minutes = $minutes
            Streaming = $ui.Mode.SelectedIndex -eq 1; Scenario = $ui.Scenario.Text
        })
    })
    $ui.Approve.Add_Click({ Send-DashboardAction Approve })
    $ui.Stop.Add_Click({
        if ([Windows.MessageBox]::Show($window, 'Remove this simulated session and verify cleanup?', 'Confirm cleanup', 'YesNo', 'Warning') -eq 'Yes') {
            Send-DashboardAction Stop
        }
    })
    $ui.Connect.Add_Click({ [void][Windows.MessageBox]::Show($window, 'Demo: an IAP tunnel would open on loopback and launch Remote Desktop.', 'Connect RDP') })
    $ui.Moonlight.Add_Click({ [void][Windows.MessageBox]::Show($window, 'Demo: Moonlight would launch after private peer and guest readiness checks.', 'Connect Moonlight') })
    $ui.FinishSetup.Add_Click({ Send-DashboardAction FinishSetup })
    $timer = [Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [timespan]::FromSeconds(1)
    $timer.Add_Tick({ Send-DashboardAction Tick })
    Render-Dashboard
    if ($SmokeTest) {
        if ($ui.Approve.IsEnabled -or $ui.Connect.IsEnabled) { throw 'Idle actions are not gated.' }
        $ui.Review.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if (!$ui.Approve.IsEnabled -or !$ui.Plan.Text.Contains('5 to add')) { throw 'Plan review did not render.' }
        $ui.Approve.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if ($ui.Approve.IsEnabled -or $ui.Review.IsEnabled -or $script:session.Phase -ne 'Deploying') {
            throw 'Approval did not start and lock the simulated deployment.'
        }
        $script:session.Next = [datetimeoffset]::UtcNow.AddSeconds(-1).ToString('o')
        Send-DashboardAction Tick
        if (!$ui.Connect.IsEnabled -or !$ui.Stop.IsEnabled -or $ui.Moonlight.IsEnabled) { throw 'RDP action gating failed.' }
        Send-DashboardAction Stop
        $script:session.Next = [datetimeoffset]::UtcNow.AddSeconds(-1).ToString('o')
        Send-DashboardAction Tick
        if ($ui.Phase.Text -ne 'Cleanup verified' -or !$ui.Review.IsEnabled) { throw 'Cleanup UI did not recover.' }
        'Dashboard WPF action smoke test passed.'
        return
    }
    $timer.Start()
    [void]$window.ShowDialog()
    $timer.Stop()
} finally {
    if ($SmokeTest -and $stateDir) {
        foreach ($file in 'offline-session-v1.json','offline-session-v1.json.tmp') {
            Remove-Item -LiteralPath (Join-Path $stateDir $file) -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $stateDir
    }
    if ($owned) { $guard.ReleaseMutex() }
    $guard.Dispose()
}
