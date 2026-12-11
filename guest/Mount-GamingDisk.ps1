#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param([switch]$InitializeEmpty, [switch]$LibraryOnly)

function Get-GamingDiskMountAction($Disk, $Partitions, [bool]$Initialize) {
    if (!$Disk -or $Disk.IsBoot -or $Disk.IsSystem -or $Disk.IsOffline -or $Disk.IsReadOnly -or $Disk.Size -ne 20GB) {
        throw 'The identified disk is outside the supported online 20 GiB data-disk profile.'
    }
    if ($Disk.PartitionStyle -eq 'RAW') {
        if (!$Initialize -or $Disk.NumberOfPartitions -or @($Partitions).Count) { throw 'RAW disk requires explicit first-use initialization.' }
        return 'initialize'
    }
    $data = @($Partitions | Where-Object GptType -eq '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}')
    $unexpected = @($Partitions | Where-Object GptType -notin '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}','{e3c9e316-0b5c-4db8-817d-f92df00215ae}')
    if ($Disk.PartitionStyle -ne 'GPT' -or $data.Count -ne 1 -or $unexpected.Count) {
        throw 'Existing disk layout is unexpected. No partition was modified.'
    }
    return 'mount'
}

if ($LibraryOnly) { return }
$ErrorActionPreference = 'Stop'
$metadata = 'http://metadata.google.internal/computeMetadata/v1/instance'
$headers = @{ 'Metadata-Flavor' = 'Google' }
$name = Invoke-RestMethod "$metadata/attributes/gaming-game-disk" -Headers $headers -TimeoutSec 5
if ($name -cnotmatch '^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$') { throw 'No approved game disk in instance metadata.' }
$devices = Invoke-RestMethod "$metadata/disks/?recursive=true" -Headers $headers -TimeoutSec 5
$expected = @($devices | Where-Object { $_.deviceName -ceq 'cg-game-library' -and $_.index -gt 0 -and $_.mode -eq 'READ_WRITE' })
if ($expected.Count -ne 1) { throw 'Could not identify a unique approved attachment in Compute Engine metadata.' }
$matchesBySerial = @(Get-Disk | Where-Object { $_.SerialNumber -and $_.SerialNumber.Trim() -ceq 'cg-game-library' })
if ($matchesBySerial.Count -ne 1) { throw 'Windows did not expose one exact device serial match. No disk was changed.' }
$disk = $matchesBySerial[0]
$partitions = if ($disk.PartitionStyle -ne 'RAW') { @(Get-Partition -DiskNumber $disk.Number) }
$action = Get-GamingDiskMountAction $disk @($partitions | Where-Object { $_ }) $InitializeEmpty
$occupied = Get-Partition -DriveLetter G -ErrorAction SilentlyContinue
if (($occupied -and $occupied.DiskNumber -ne $disk.Number) -or (!$occupied -and (Get-PSDrive G -ErrorAction SilentlyContinue))) {
    throw 'G: is already assigned to another device.'
}
if ($action -eq 'mount') {
    $partition = $partitions | Where-Object GptType -eq '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'
    $volume = Get-Volume -Partition $partition
    if ($volume.FileSystem -ne 'NTFS' -or $volume.FileSystemLabel -cne 'CloudGamingLibrary') {
        throw 'Existing volume is not the initialized game library. No volume was modified.'
    }
    if ($partition.DriveLetter -ne 'G' -and $PSCmdlet.ShouldProcess($name, 'Assign G: to the existing verified library')) {
        Set-Partition -InputObject $partition -NewDriveLetter G
    }
    return
}
if (!$PSCmdlet.ShouldProcess($name, 'Verify every byte is zero, then initialize GPT and create the G: NTFS library')) { return }

# No short prefix check: an unrecognized or damaged partition table can also look RAW.
if (!( 'GamingZeroDisk' -as [type] )) {
Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class GamingZeroDisk {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security,
        uint disposition, uint flags, IntPtr template);
    public static bool IsBlank(int number, long size) {
        using (var handle = CreateFile(@"\\.\PhysicalDrive" + number, 0x80000000, 3,
                   IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            using (var stream = new FileStream(handle, FileAccess.Read, 1024 * 1024)) {
                return IsBlankStream(stream, size);
            }
        }
    }
    public static bool IsBlankStream(Stream stream, long size) {
        var bytes = new byte[1024 * 1024];
        var words = new ulong[bytes.Length / sizeof(ulong)];
        while (size > 0) {
            int count = stream.Read(bytes, 0, (int)Math.Min(size, bytes.Length));
            if (count == 0 || count % sizeof(ulong) != 0) return false;
            Buffer.BlockCopy(bytes, 0, words, 0, count);
            for (int i = 0; i < count / sizeof(ulong); i++)
                if (words[i] != 0) return false;
            size -= count;
        }
        return true;
    }
}
"@
}
if (![GamingZeroDisk]::IsBlank($disk.Number, $disk.Size)) { throw 'Blank disk verification failed. No disk was initialized.' }
$fresh = Get-Disk -Number $disk.Number
if ($fresh.UniqueId -cne $disk.UniqueId -or $fresh.SerialNumber -cne $disk.SerialNumber -or
    (Get-GamingDiskMountAction $fresh @() $true) -ne 'initialize') {
    throw 'Disk identity or layout changed during verification.'
}
Initialize-Disk -InputObject $fresh -PartitionStyle GPT
$partition = New-Partition -DiskNumber $fresh.Number -UseMaximumSize -DriveLetter G
Format-Volume -Partition $partition -FileSystem NTFS -NewFileSystemLabel 'CloudGamingLibrary' -Confirm:$false
