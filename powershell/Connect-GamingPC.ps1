#Requires -Version 7.0
[CmdletBinding(DefaultParameterSetName='Rdp')]
param(
    [ValidatePattern('^[a-f0-9]{8}$')][string]$RunId,
    [Parameter(ParameterSetName='Rdp')][ValidateRange(1024,65535)][int]$LocalPort = 13389,
    [Parameter(ParameterSetName='Rdp')][switch]$ResetPassword,
    [Parameter(ParameterSetName='Rdp')][switch]$ResetPasswordOnly,
    [Parameter(ParameterSetName='Rdp')][ValidatePattern('^[a-zA-Z][a-zA-Z0-9-]{0,18}$')][string]$User = 'gamingadmin',
    [Parameter(Mandatory,ParameterSetName='Moonlight')][switch]$Moonlight,
    [Parameter(ParameterSetName='Moonlight')][switch]$Launch,
    [Parameter(ParameterSetName='Moonlight')][ValidatePattern('^[1-9]\d{2,3}x[1-9]\d{2,3}$')][string]$Resolution = '1920x1080',
    [Parameter(ParameterSetName='Moonlight')][ValidateRange(10,240)][int]$Fps = 60,
    [Parameter(ParameterSetName='Moonlight')][ValidateRange(1,150)][int]$BitrateMbps = 20
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Common.ps1')
$context = if ($RunId) { Get-GamingContext $RunId } else { Get-GamingContext -ActiveOnly }
$status = Get-GamingStatus $context
if ($status.Infrastructure -ne 'RUNNING') { throw 'The selected VM is not running.' }
if ($Moonlight) {
    if (!$context.Manifest.streaming) { throw 'Streaming was not enabled for this session.' }
    $ip = $status.TailscaleIPv4
    if ($ip -notmatch '^100\.(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.\d{1,3}\.\d{1,3}$' -or !$status.Checks.StreamFirewall) {
        throw 'Sign in to Tailscale from the VM using IAP RDP, then wait for its private streaming firewall rules.'
    }
    $tailscale = Get-Command tailscale.exe -ErrorAction SilentlyContinue
    if (!$tailscale) {
        $installed = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
        if (!(Test-Path -LiteralPath $installed)) { throw 'Install and sign in to Tailscale on this client first.' }
        $tailscale = Get-Command $installed
    }
    $raw = & $tailscale.Source status --json
    if ($LASTEXITCODE) { throw 'Could not read local Tailscale status.' }
    $local = ($raw -join [Environment]::NewLine) | ConvertFrom-Json -AsHashtable
    $peer = @($local.Peer.Values | Where-Object { $_.HostName -eq $context.Candidate.name -and $ip -in $_.TailscaleIPs })
    if ($local.BackendState -ne 'Running' -or $peer.Count -ne 1) { throw 'The expected VM was not found on this tailnet.' }
    & $tailscale.Source ping --c=3 $ip
    if ($LASTEXITCODE) { throw 'Tailscale could not reach the host.' }
    if ($Launch) {
        if (!(Test-GamingMoonlightLaunch $status)) { throw 'Pair Moonlight and hand off to the console before launching.' }
        $client = (Get-Command Moonlight.exe -ErrorAction SilentlyContinue).Source
        if (!$client) { $client = Join-Path $env:ProgramFiles 'Moonlight Game Streaming\Moonlight.exe' }
        if (!(Test-Path -LiteralPath $client)) { throw 'Install Moonlight PC before using -Launch.' }
        Start-Process -FilePath $client -ArgumentList (Get-GamingMoonlightArguments $ip $Resolution $Fps $BitrateMbps)
        return
    }
    "Add $ip as a host in Moonlight. Pair interactively using the Sunshine UI at https://localhost:47990 inside the VM."
    return
}
$scope = @("--project=$($context.Manifest.project)", "--zone=$($context.Candidate.zone)")
if ($ResetPassword -or $ResetPasswordOnly) {
    Write-Host 'Google Cloud displays the Windows password in this terminal. Keep it private.'
    & gcloud.cmd compute reset-windows-password $context.Candidate.name @scope "--user=$User"
    if ($LASTEXITCODE) { throw 'Windows password reset failed. Try again after the guest agent finishes initializing.' }
}
if ($ResetPasswordOnly) { return }
Write-Host "Keep this tunnel window open. In a second terminal run mstsc /v:127.0.0.1:$LocalPort and sign in as .\$User."
& gcloud.cmd compute start-iap-tunnel $context.Candidate.name 3389 @scope "--local-host-port=127.0.0.1:$LocalPort"
if ($LASTEXITCODE) { throw 'The IAP tunnel exited with an error.' }
