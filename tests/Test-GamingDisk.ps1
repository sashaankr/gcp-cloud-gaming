#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'powershell/GamingPC.Disk.ps1')
$name = 'gcp-cloud-gaming-library-fixture'
$source = "projects/test-project/zones/asia-southeast1-c/disks/$name"
$disk = @{ name=$name; id='123456'; selfLink="https://www.googleapis.com/compute/v1/$source";
    zone='mock/zones/asia-southeast1-c'; type='mock/diskTypes/pd-balanced'; sizeGb='20'; status='READY';
    labels=@{purpose='cloud-gaming-library'} }
Assert-GamingDiskIdentity $disk test-project $name 123456 -Detached
function Assert-Rejected([scriptblock]$Action) {
    try { & $Action } catch { return }
    throw 'An unsafe disk scenario passed validation.'
}
Assert-Rejected { Assert-GamingDiskIdentity $disk test-project $name 999999 -Detached }
$disk.zone = 'zones/asia-east1-b'
Assert-Rejected { Assert-GamingDiskIdentity $disk test-project $name 123456 -Detached }
$disk.zone = 'mock/zones/asia-southeast1-c'
$disk.users = @('instances/another-writer')
Assert-Rejected { Assert-GamingDiskIdentity $disk test-project $name 123456 -Detached }
$attachment = @{ source=$source; deviceName='cg-game-library'; mode='READ_WRITE'; boot=$false; autoDelete=$false }
if (!(Test-GamingDiskAttachment @($attachment) $source -Observed)) { throw 'Expected valid attachment.' }
$attachment.autoDelete = $true
if (Test-GamingDiskAttachment @($attachment) $source -Observed) { throw 'Auto-deleting disk was accepted.' }
$attachment.autoDelete = $false
if (Test-GamingDiskAttachment @($attachment,$attachment) $source -Observed) { throw 'Extra disk was accepted.' }
if (Test-GamingDiskAttachment @($attachment) 'projects/another-project/zones/asia-southeast1-c/disks/wrong' -Observed) {
    throw 'Unexpected disk source was accepted.'
}

$env:GAMING_DISK_TEST_HELPER = Join-Path $repo 'powershell/guest/Mount-GamingDisk.ps1'
try {
    & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command {
        $ErrorActionPreference = 'Stop'
        . $env:GAMING_DISK_TEST_HELPER -LibraryOnly
        $disk = @{ Size=20GB; PartitionStyle='RAW'; NumberOfPartitions=0 }
        if ((Get-GamingDiskMountAction $disk @() $true) -ne 'initialize') { throw 'New RAW disk was not eligible.' }
        function Assert-Rejected([scriptblock]$Action) {
            try { & $Action } catch { return }
            throw 'Unsafe mount passed validation.'
        }
        $gameId = '6346856502731866284'
        $boot = @{ Number=0; BusType='NVMe'; UniqueId='eui.6B1D8F5BB5B67EFE0000000000000000'; IsBoot=$true }
        $game = @{ Number=1; BusType='NVMe'; UniqueId='eui.5814905CB5B600AC0000000000000000';
            SerialNumber='5814_905C_B5B6_00AC_0000_0000_0000_0000.' }
        $entry = @{deviceName='cg-game-library';index=1;mode='READ_WRITE';interface='NVME';nvmeNamespaceIdentifier=$gameId}
        $metadata = [pscustomobject]@{ value=@(@{deviceName='persistent-disk-0';index=0;mode='READ_WRITE';
            interface='NVME';nvmeNamespaceIdentifier='7718482960436330238'},$entry) }
        if ((Get-GamingApprovedDisk $metadata @($boot,$game) $gameId).Number -ne 1) { throw 'Observed NVMe disk did not resolve.' }
        if ((Get-GamingApprovedDisk $metadata.value @($boot,$game) $gameId).Number -ne 1) { throw 'Unwrapped metadata array did not resolve.' }
        $entry.nvmeNamespaceIdentifier = [int64]6346856502731866284
        if ((Get-GamingApprovedDisk $metadata @($boot,$game) $gameId).Number -ne 1) { throw 'Exact JSON integer mapping did not resolve.' }
        Assert-Rejected { Get-GamingApprovedDisk $metadata @($boot,$game) '7718482960436330238' }
        Assert-Rejected { Get-GamingApprovedDisk $metadata @($game,$game) $gameId }
        Assert-Rejected { Get-GamingApprovedDisk @($entry,$entry) @($game) $gameId }
        Assert-Rejected { Get-GamingApprovedDisk $metadata @($game) '' }
        $game.UniqueId = 'eui.5814905CB5B600AC0000000000000001'
        Assert-Rejected { Get-GamingApprovedDisk $metadata @($game) $gameId }
        $entry.nvmeNamespaceIdentifier = [double]6346856502731866284
        Assert-Rejected { Get-GamingApprovedDisk $metadata @($game) $gameId }
        if ((ConvertTo-GamingNamespaceId '18446744073709551615').ToString('X16') -cne 'FFFFFFFFFFFFFFFF') { throw 'UInt64 boundary lost precision.' }
        Assert-Rejected { ConvertTo-GamingNamespaceId '18446744073709551616' }
        $scsi = @{ Number=3; BusType='SCSI'; SerialNumber='cg-game-library ' }
        $entry.interface = 'SCSI'
        if ((Get-GamingApprovedDisk @($entry) @($game,$scsi) '').Number -ne 3) { throw 'Exact non-NVMe serial mapping regressed.' }
        Assert-Rejected { Get-GamingDiskMountAction $disk @() $false }
        $disk.IsBoot = $true
        Assert-Rejected { Get-GamingDiskMountAction $disk @() $true }
        $disk.IsBoot = $false
        $disk.NumberOfPartitions = 1
        Assert-Rejected { Get-GamingDiskMountAction $disk @() $true }
        $disk.PartitionStyle = 'GPT'
        Assert-Rejected { Get-GamingDiskMountAction $disk @() $true }
        $partition = @{ GptType='{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}' }
        if ((Get-GamingDiskMountAction $disk @($partition) $true) -ne 'mount') { throw 'Existing disk could be formatted.' }
        $code = [regex]::Match((Get-Content -LiteralPath $env:GAMING_DISK_TEST_HELPER -Raw), '(?s)Add-Type -TypeDefinition @"\r?\n(.*?)\r?\n"@')
        if (!$code.Success) { throw 'Raw scanner source missing.' }
        Add-Type -TypeDefinition $code.Groups[1].Value
        $bytes = New-Object byte[] (2MB)
        $updates = New-Object 'System.Collections.Generic.List[long]'
        $progress = [Action[long]]{ param([long]$scanned) $updates.Add($scanned) }
        if (![GamingZeroDisk]::IsBlankStream([IO.MemoryStream]::new($bytes), $bytes.Length, $progress)) { throw 'Zero media was rejected.' }
        if (($updates -join ',') -ne '1048576,2097152') { throw 'Scan progress did not advance to the full length.' }
        $bytes[$bytes.Length-1] = 1
        $updates.Clear()
        if ([GamingZeroDisk]::IsBlankStream([IO.MemoryStream]::new($bytes), $bytes.Length, $progress)) { throw 'Scanner missed the last byte.' }
        if (($updates -join ',') -ne '1048576') { throw 'Scan reported completion despite nonzero data.' }
        if ([GamingZeroDisk]::IsBlankStream([IO.MemoryStream]::new((New-Object byte[] 8)), 16)) { throw 'Short read passed.' }
        'PASS: Windows PowerShell 5.1 rejects unknown layouts and detects nonzero data at the end of media.'
        exit 0
    }
    if ($LASTEXITCODE) { throw 'Guest disk tests failed.' }
} finally { Remove-Item Env:GAMING_DISK_TEST_HELPER }
'PASS: retained disk identity, exclusive writer, and attachment protections.'

# Exercise Terraform's lifecycle guard using its built-in provider. Only local fixture state is created.
$guardPattern = '(?m)prevent_destroy\s*=\s*true'
$canonical = Get-Content (Join-Path $repo 'terraform/game-disk/main.tf') -Raw
if ($canonical -notmatch $guardPattern) { throw 'Missing permanent lifecycle guard.' }
$temp = Join-Path ([IO.Path]::GetTempPath()) ("game-disk-lifecycle-test-" + [guid]::NewGuid().ToString('N'))
$stage = Join-Path $temp 'review'
$null = New-Item -ItemType Directory -Path $stage -Force
$fixture = @(
    'resource "terraform_data" "fixture" {'
    '  lifecycle { prevent_destroy = true }'
    '}'
) -join [Environment]::NewLine
Set-Content -LiteralPath (Join-Path $temp 'main.tf') -Value $fixture
Set-Content -LiteralPath (Join-Path $stage 'main.tf') -Value ($fixture.Replace('prevent_destroy = true','prevent_destroy = false'))
& terraform "-chdir=$temp" apply -auto-approve -no-color | Out-Null
if ($LASTEXITCODE) { throw 'Could not create local Terraform fixture.' }
$blocked = & terraform "-chdir=$temp" plan -destroy -no-color 2>&1
if (!$LASTEXITCODE -or ($blocked -join ' ') -notmatch 'Instance cannot be destroyed') { throw 'Canonical destroy did not fail closed.' }
& terraform "-chdir=$stage" plan -destroy -no-color "-state=$temp/terraform.tfstate" "-out=$temp/approved.tfplan" | Out-Null
if ($LASTEXITCODE) { throw 'Isolated local destroy planning failed.' }
$updated = $fixture.Replace('  lifecycle', '  input = "state changed"' + [Environment]::NewLine + '  lifecycle')
Set-Content -LiteralPath (Join-Path $temp 'main.tf') -Value $updated
& terraform "-chdir=$temp" apply -auto-approve -no-color | Out-Null
if ($LASTEXITCODE) { throw 'Could not advance the local state serial.' }
$stale = & terraform "-chdir=$temp" apply -no-color approved.tfplan 2>&1
if (!$LASTEXITCODE -or ($stale -join ' ') -notmatch 'Saved plan is stale') { throw 'Terraform accepted a stale state serial.' }
& terraform "-chdir=$stage" plan -destroy -no-color "-state=$temp/terraform.tfstate" "-out=$temp/approved.tfplan" | Out-Null
if ($LASTEXITCODE) { throw 'Could not refresh the local fixture destroy plan.' }
& terraform "-chdir=$temp" apply -no-color approved.tfplan | Out-Null
if ($LASTEXITCODE) { throw 'The approved local destroy plan failed.' }
$remaining = & terraform "-chdir=$temp" state list
if ($LASTEXITCODE -or $remaining) { throw 'The local fixture was not fully removed.' }
'PASS: canonical disk lifecycle guard blocks direct destroy and permits isolated approved deletion planning.'
