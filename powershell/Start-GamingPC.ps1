#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]+$')][string]$Project,
    [ValidatePattern('^user:[^@\s]+@[^@\s]+$')][string]$IapMember,
    [ValidateSet('g2-standard-4','g2-standard-8')][string]$MachineType = 'g2-standard-4',
    [ValidateSet('Singapore','Taiwan')][string]$Region = 'Singapore',
    [ValidateRange(15,480)][int]$SessionMinutes = 60,
    [switch]$Streaming,
    [ValidatePattern('^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$')][string]$GameDiskName,
    [ValidatePattern('^\d+$')][string]$GameDiskId,
    [switch]$LaunchMoonlight,
    [ValidatePattern('^[1-9]\d{2,3}x[1-9]\d{2,3}$')][string]$Resolution = '1920x1080',
    [ValidateRange(10,240)][int]$Fps = 60,
    [ValidateRange(1,150)][int]$BitrateMbps = 20,
    [ValidateRange(0,1000)][double]$EstimateBitrateMbps = 15,
    [ValidateRange(0,10)][double]$EstimateEgressUsdPerGiB = 0.12,
    [ValidateRange(1,45)][int]$WaitMinutes = 25,
    [switch]$Deploy
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Common.ps1')
if ($LaunchMoonlight -and !$Streaming) { throw 'Use -Streaming with -LaunchMoonlight.' }
if ($Streaming -and !$PSBoundParameters.ContainsKey('EstimateBitrateMbps')) { $EstimateBitrateMbps = $BitrateMbps }
if (!$IapMember) {
    $account = & gcloud.cmd auth list --filter=status:ACTIVE '--format=value(account)'
    if ($LASTEXITCODE -or @($account).Count -ne 1 -or $account -notmatch '^[^@\s]+@[^@\s]+$') {
        throw 'Set a valid IAP user with -IapMember or sign in to gcloud.'
    }
    $IapMember = "user:$account"
}
New-Item -ItemType Directory -Path $GamingStateRoot -Force | Out-Null
$review = Join-Path $GamingStateRoot ("review-{0}.txt" -f [guid]::NewGuid().ToString('N').Substring(0,8))
$params = @{
    Profile = 'Gaming'; Project = $Project; IapMember = $IapMember; GamingMachine = $MachineType
    PrimaryRegion = $Region; SessionMinutes = $SessionMinutes; EnableStreaming = $Streaming; ReviewPath = $review
}
if ($GameDiskName -or $GameDiskId) {
    $params.GameDiskName = $GameDiskName
    $params.GameDiskId = $GameDiskId
}
$plan = @(& $GamingRunner @params)
$id = $plan | Where-Object { $_ -match '^Run ID: [0-9a-f]{8}$' } | Select-Object -Last 1
if (!$id) { throw 'The fallback runner did not produce a reviewable batch.' }
$runId = $id.Split(' ')[-1]
$context = Get-GamingContext $runId
"Plans: $review"
$plan
"List-price estimate for $SessionMinutes minutes before credits and taxes. Transfer assumes $EstimateBitrateMbps Mbps for the full session at an illustrative USD $EstimateEgressUsdPerGiB/GiB."
Get-GamingCost $MachineType $SessionMinutes $EstimateBitrateMbps $EstimateEgressUsdPerGiB | Format-Table -AutoSize | Out-Host
if ($context.Manifest.gameDisk) { Get-GamingDiskNotice $GameDiskName $GameDiskId | Write-Warning }
if (!$Deploy) { return }

Write-Host 'Review the saved plans and costs before approving. Only one VM can win the bounded fallback.'
$approval = Read-Host "Type DEPLOY $runId to apply this exact batch"
if ($approval -cne "DEPLOY $runId") { 'No resources were created.'; return }
& $GamingRunner -Apply -RunId $runId -ApprovedManifestHash $context.ManifestHash
$context = Get-GamingContext $runId
if ($context.Phase -ne 'WINNER') { return }

# Keep teardown running locally after the command returns. Compute Engine independently limits the VM lifetime.
$monitorLog = Join-Path $context.Directory 'monitor.log'
try {
    $monitorParameters = @{
        FilePath = (Join-Path $PSHOME 'pwsh.exe')
        ArgumentList = "-NoProfile -NonInteractive -File ""$GamingRunner"" -MonitorWinner -RunId $runId -ApprovedManifestHash $($context.ManifestHash)"
        WindowStyle = 'Hidden'; PassThru = $true; RedirectStandardOutput = $monitorLog; RedirectStandardError = "$monitorLog.err"
    }
    $monitor = Start-Process @monitorParameters
} catch {
    & $GamingRunner -StopWinner -RunId $runId -ApprovedManifestHash $context.ManifestHash
    throw 'Could not start the cleanup monitor. The VM was removed.'
}
Write-Host "VM is running. From the repository root, run .\powershell\Connect-GamingPC.ps1 -RunId $runId -ResetPassword in another terminal."
Write-Host "Local cleanup monitor PID $($monitor.Id). Log: $monitorLog"
$watch = [Diagnostics.Stopwatch]::StartNew()
$previous = ''
while ($watch.Elapsed.TotalMinutes -lt $WaitMinutes) {
    $context = Get-GamingContext $runId
    $status = Get-GamingStatus $context
    $current = "$($status.Infrastructure) / $($status.GuestPhase) / $($status.Step)"
    if ($current -ne $previous) { Write-Host $current; $previous = $current }
    if ($monitor.HasExited -and $monitor.ExitCode -ne 0) {
        & $GamingRunner -StopWinner -RunId $runId -ApprovedManifestHash $context.ManifestHash
        throw "Cleanup monitor failed. Session cleanup was verified. See $monitorLog.err."
    }
    if ($status.GuestPhase -eq 'failed') {
        & $GamingRunner -StopWinner -RunId $runId -ApprovedManifestHash $context.ManifestHash
        throw "Guest installation failed at $($status.Step). Session cleanup was verified."
    }
    if ($LaunchMoonlight -and (Test-GamingMoonlightLaunch $status)) {
        & (Join-Path $PSScriptRoot 'Connect-GamingPC.ps1') -RunId $runId -Moonlight -Launch -Resolution $Resolution -Fps $Fps -BitrateMbps $BitrateMbps
        $status
        return
    }
    if ($status.Infrastructure -eq 'SESSION_CLEAN' -or $status.GuestPhase -eq 'ready' -or
        (!$LaunchMoonlight -and $status.GuestPhase -in 'awaiting-authentication','awaiting-stream-test')) {
        $status
        return
    }
    Start-Sleep -Seconds 15
}
Write-Warning 'Guest readiness wait expired. The independent VM limit and cleanup monitor remain active.'
$status
