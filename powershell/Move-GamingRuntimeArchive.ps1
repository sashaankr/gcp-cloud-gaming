#Requires -Version 7.0
[CmdletBinding(DefaultParameterSetName='Preview')]
param(
    [Parameter(ParameterSetName='Archive')][switch]$ArchiveConfirmedInactive,
    [Parameter(Mandatory, ParameterSetName='Verify')][ValidatePattern('^[0-9a-f]{32}$')][string]$VerifyArchive,
    [Parameter(Mandatory, ParameterSetName='Restore')][ValidatePattern('^[0-9a-f]{32}$')][string]$RestoreArchive,
    [switch]$LibraryOnly
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Runtime.ps1')

function Get-LegacyArtifacts([string]$Repository) {
    $fixed = '.dashboard-data','.terraform','.terraform-fallback','.terraform-game-disks',
        'terraform.tfstate','terraform.tfstate.backup','terraform.tfvars','tfplan','tfplan.txt','package.jso','README.m'
    Get-ChildItem -LiteralPath $Repository -Force | Where-Object {
        $_.Name -in $fixed -or (!$_.PSIsContainer -and $_.Name -match '\.tfplan(?:\..*)?$')
    }
}

function Get-ArchiveInventory([string]$Base, $Items) {
    foreach ($item in $Items) {
        $entries = @($item)
        if ($item.PSIsContainer) { $entries += @(Get-ChildItem -LiteralPath $item.FullName -Recurse -Force) }
        foreach ($entry in $entries) {
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Legacy artifacts contain a link or reparse point.' }
            [pscustomobject]@{
                path = [IO.Path]::GetRelativePath($Base, $entry.FullName)
                directory = [bool]$entry.PSIsContainer
                hash = if (!$entry.PSIsContainer) { (Get-FileHash -LiteralPath $entry.FullName).Hash }
            }
        }
    }
}

function Assert-ArchiveInventory([string]$Data, $Inventory) {
    $actual = @(Get-ArchiveInventory $Data (Get-ChildItem -LiteralPath $Data -Force))
    $expectedLines = @($Inventory | ForEach-Object { "$($_.path)|$($_.directory)|$($_.hash)" } | Sort-Object)
    $actualLines = @($actual | ForEach-Object { "$($_.path)|$($_.directory)|$($_.hash)" } | Sort-Object)
    if (($expectedLines -join "`n") -cne ($actualLines -join "`n")) { throw 'Archive contents differ from the recorded inventory.' }
}

function Assert-LegacyInactive($Items) {
    foreach ($item in $Items) {
        $files = if ($item.PSIsContainer) { @(Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force) } else { @($item) }
        foreach ($file in $files) {
            if ($file.Name -eq 'terraform.tfstate') {
                $state = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
                if (!$state.lineage -or $state.resources.Count) { throw 'A current Terraform state is not verified empty.' }
            }
            if ($file.Name -eq 'execution.log' -and (Get-Content -LiteralPath $file.FullName -Tail 1) -notmatch ' (CLEAN|SESSION_CLEAN) ') {
                throw 'A legacy journal has unresolved work.'
            }
        }
    }
}

function Save-LegacyArchive([string]$Repository, [string]$Archive, $Items) {
    $base = (Get-Item -LiteralPath $Repository).FullName
    $inventory = @(Get-ArchiveInventory $base $Items)
    Assert-LegacyInactive $Items
    $data = Join-Path $Archive 'data'
    New-Item -ItemType Directory -Path $data | Out-Null
    foreach ($item in $Items) { Copy-Item -LiteralPath $item.FullName -Destination $data -Recurse -Force }
    Assert-ArchiveInventory $data $inventory
    $inventory | ConvertTo-Json -AsArray | Set-Content -LiteralPath (Join-Path $Archive 'checksums.json')
    # Recheck source bytes before removing the recoverable originals.
    $current = @(Get-LegacyArtifacts $base)
    Assert-ArchiveInventorySubset $base $inventory $current
    foreach ($item in $current) {
        $expected = Join-Path $base $item.Name
        if ($item.FullName -cne $expected -or $item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe source path.' }
        Remove-Item -LiteralPath $expected -Recurse -Force
    }
}

function Assert-ArchiveInventorySubset([string]$Base, $Inventory, $Items) {
    $actual = @(Get-ArchiveInventory $Base $Items)
    $before = @($Inventory | Sort-Object path | ConvertTo-Json -AsArray -Compress)
    $after = @($actual | Sort-Object path | ConvertTo-Json -AsArray -Compress)
    if ($before -cne $after) { throw 'Legacy files changed during migration. Close all gaming processes before retrying.' }
}

function Restore-LegacyArchive([string]$Repository, [string]$Archive) {
    $data = Join-Path $Archive 'data'
    $inventory = @(Get-Content -LiteralPath (Join-Path $Archive 'checksums.json') -Raw | ConvertFrom-Json)
    Assert-ArchiveInventory $data $inventory
    $items = @(Get-ChildItem -LiteralPath $data -Force)
    foreach ($item in $items) {
        if (Test-Path -LiteralPath (Join-Path $Repository $item.Name)) { throw 'Restore would overwrite existing data.' }
    }
    foreach ($item in $items) { Copy-Item -LiteralPath $item.FullName -Destination $Repository -Recurse -Force }
    Assert-ArchiveInventorySubset $Repository $inventory @(Get-LegacyArtifacts $Repository)
}

if ($LibraryOnly) { return }
$repo = Split-Path -Parent $PSScriptRoot
if ($RestoreArchive -or $VerifyArchive) {
    $id = if ($RestoreArchive) { $RestoreArchive } else { $VerifyArchive }
    $archive = Join-Path (Get-GamingRuntimeRoot) "archive/$id"
    if ($RestoreArchive) { Restore-LegacyArchive $repo $archive }
    else {
        Assert-ArchiveInventory (Join-Path $archive 'data') @(Get-Content -LiteralPath (Join-Path $archive 'checksums.json') -Raw | ConvertFrom-Json)
    }
    "Archive $id verified."
    return
}
$artifacts = @(Get-LegacyArtifacts $repo)
if (!$ArchiveConfirmedInactive) { $artifacts | Select-Object Name, PSIsContainer; return }
if (!$artifacts) { 'No legacy runtime artifacts remain.'; return }
$root = Initialize-GamingRuntime
$id = [guid]::NewGuid().ToString('N')
$archive = Join-Path $root "archive/$id"
Save-LegacyArchive $repo $archive $artifacts
"Archive $id verified. Historical plans are outside active runtime paths."
