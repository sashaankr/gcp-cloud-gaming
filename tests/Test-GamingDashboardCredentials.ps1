#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { return }
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'powershell/GamingPC.Credentials.ps1')
$root = Join-Path ([IO.Path]::GetTempPath()) ('gaming-credential-test-' + [guid]::NewGuid().ToString('N'))
$GamingStateRoot = New-Item -ItemType Directory -Path $root | Select-Object -ExpandProperty FullName
$mockPassword = 'offline-fixture-password!'
$script:resets = 0
$script:mode = 'success'
$script:vmId = '1234'
$script:expiry = [DateTimeOffset]::UtcNow.AddMinutes(15)
function Get-GamingContext($id) { $context }
function Get-GamingStatus($ctx) {
    @{ Infrastructure = 'RUNNING'; GuestPhase = 'ready'; CloudDeletionUtc = $script:expiry.ToString('o')
       CloudInstanceId = $script:vmId; Instance = $ctx.Candidate.name }
}
function gcloud.cmd {
    if ($args[0..2] -join ' ' -ne 'compute reset-windows-password gcp-cloud-gaming-ffe112233-1') { throw 'Unexpected mock operation.' }
    if ('--quiet' -notin $args -or '--no-log-http' -notin $args -or $env:CLOUDSDK_CORE_DISABLE_FILE_LOGGING -ne 'true') { throw 'Unsafe SDK options.' }
    $script:resets++
    $global:LASTEXITCODE = if ($script:mode -eq 'success') { 0 } else { 1 }
    if ($script:mode -eq 'success') { @{ username = 'gamingadmin'; password = $mockPassword } | ConvertTo-Json -Compress }
}
try {
    $dir = New-Item -ItemType Directory -Path "$root/fe112233" | Select-Object -ExpandProperty FullName
    $context = [pscustomobject]@{ RunId = 'fe112233'; Phase = 'WINNER'; Directory = $dir; ManifestHash = 'A' * 64
        Manifest = @{ project = 'test-project' }; Candidate = @{ name = 'gcp-cloud-gaming-ffe112233-1'; zone = 'asia-southeast1-c' } }
    if ((Invoke-GamingDashboardCredentials $context).state -ne 'unavailable') { throw 'Generated without approval.' }
    Set-Content -LiteralPath "$dir/dashboard-credentials-approved" -Value $context.ManifestHash -NoNewline
    if ((Invoke-GamingDashboardCredentials $context -ReadOnly).state -ne 'retry' -or $script:resets) { throw 'Viewing triggered a reset.' }
    $first = Invoke-GamingDashboardCredentials $context
    if ($first.state -ne 'ready' -or $first.password) { throw 'Preparation did not return status only.' }
    $saved = Get-Content -LiteralPath "$dir/windows-credential.dpapi" -Raw
    if ($saved.Contains($mockPassword) -or !$saved) { throw 'Credential was not stored as ciphertext.' }
    # Reload functions from disk as a fresh bridge would do.
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'powershell/GamingPC.Credentials.ps1')
    if ((Invoke-GamingDashboardCredentials $context).state -ne 'ready') { throw 'Could not reopen the protected record.' }
    $returned = Invoke-GamingDashboardCredentials $context -ReadOnly
    if ($returned.password -cne $mockPassword -or $script:resets -ne 1) { throw 'Repeated reads changed the password.' }
    $script:vmId = '1235'
    if ((Invoke-GamingDashboardCredentials $context -ReadOnly).state -ne 'unavailable') { throw 'Record accepted a different VM identity.' }
    $script:vmId = '1234'
    $script:expiry = [DateTimeOffset]::UtcNow.AddSeconds(-5)
    if ((Invoke-GamingDashboardCredentials $context -ReadOnly).state -ne 'unavailable') { throw 'Expired record exposed credentials.' }
    Remove-GamingDashboardCredentials $dir
    if (Test-Path "$dir/windows-credential.dpapi") { throw 'Cleanup left the credential record.' }
    $script:expiry = [DateTimeOffset]::UtcNow.AddMinutes(15)
    $second = New-Item -ItemType Directory -Path "$root/ambiguous" | Select-Object -ExpandProperty FullName
    $context.Directory = $second
    Set-Content -LiteralPath "$second/dashboard-credentials-approved" -Value $context.ManifestHash -NoNewline
    $script:mode = 'failure'
    if ((Invoke-GamingDashboardCredentials $context).state -ne 'blocked' -or
        (Invoke-GamingDashboardCredentials $context).state -ne 'blocked' -or $script:resets -ne 2) {
        throw 'The ambiguous reset was replayed.'
    }
    'PASS: mocked generation, Windows DPAPI, repeat and restart reads, expiry, VM identity, cleanup and ambiguous reset protection.'
} finally {
    if ((Get-Item -LiteralPath $root).FullName -ceq $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
