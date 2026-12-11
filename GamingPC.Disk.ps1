#Requires -Version 7.0
function Assert-GamingDiskIdentity($Disk, [string]$Project, [string]$Name, [string]$Id, [switch]$Detached) {
    $path = "projects/$Project/zones/asia-southeast1-c/disks/$Name"
    if ($Name -cnotmatch '^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$' -or
        $Id -cnotmatch '^\d+$' -or !$Disk -or $Disk.name -cne $Name -or [string]$Disk.id -cne $Id -or
        $Disk.selfLink -cnotmatch "/$([regex]::Escape($path))$" -or
        $Disk.zone -cnotmatch '/zones/asia-southeast1-c$' -or $Disk.type -cnotmatch '/diskTypes/pd-balanced$' -or
        [int]$Disk.sizeGb -ne 20 -or $Disk.labels.purpose -cne 'cloud-gaming-library' -or $Disk.status -ne 'READY') {
        throw 'The disk does not match the approved Singapore game disk identity and profile.'
    }
    if ($Detached -and $Disk.users) { throw 'The retained disk already has an attachment. Stop before starting another writer.' }
}

function Test-GamingDiskAttachment($Entries, [string]$Source, [switch]$Observed) {
    $attachments = @($Entries | Where-Object { $_ -and !$_.boot })
    if (!$Source) { return $attachments.Count -eq 0 }
    if ($attachments.Count -ne 1) { return $false }
    $disk = $attachments[0]
    $diskSource = $disk.source -creplace '^https://(?:www\.googleapis\.com|compute\.googleapis\.com)/compute/v1/', ''
    $device = if ($Observed) { $disk.deviceName } else { $disk.device_name }
    $mode = $disk.mode
    return $diskSource -ceq $Source -and $device -ceq 'cg-game-library' -and $mode -ceq 'READ_WRITE' -and
        (!$Observed -or $disk.autoDelete -eq $false) -and ($Observed -or !$disk.force_attach)
}

function Get-GamingDiskNotice([string]$Name, [string]$Id) {
    "Retained disk $Name (ID $Id, asia-southeast1-c): 20 GiB balanced PD, estimated USD 2.20/month while allocated, including while detached. Session teardown retains it."
}
