#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'powershell/Move-GamingRuntimeArchive.ps1') -LibraryOnly
$folder = Join-Path ([IO.Path]::GetTempPath()) ("gaming-archive-test-" + [guid]::NewGuid().ToString('N'))
$source = Join-Path $folder 'source'
$archive = Join-Path $folder 'archive'
try {
    New-Item -ItemType Directory -Path "$source/.terraform-fallback/r1" -Force | Out-Null
    $state = '{"lineage":"test-lineage","serial":7,"resources":[]}'
    Set-Content -LiteralPath "$source/terraform.tfstate" $state
    Set-Content -LiteralPath "$source/tfplan" 'mock binary payload'
    Set-Content -LiteralPath "$source/.terraform-fallback/r1/execution.log" '0 START fake vm'
    $blocked = $false
    try { Save-LegacyArchive $source $archive @(Get-LegacyArtifacts $source) } catch { $blocked = $_.Exception.Message -match 'unresolved' }
    if (!$blocked -or !(Test-Path "$source/terraform.tfstate")) { throw 'Active journal did not block migration.' }
    Set-Content -LiteralPath "$source/.terraform-fallback/r1/execution.log" '0 SESSION_CLEAN fake vm'
    $hash = (Get-FileHash -LiteralPath "$source/terraform.tfstate").Hash
    Save-LegacyArchive $source $archive @(Get-LegacyArtifacts $source)
    if (Get-LegacyArtifacts $source) { throw 'Legacy runtime was left in the active checkout.' }
    Restore-LegacyArchive $source $archive
    if ((Get-FileHash -LiteralPath "$source/terraform.tfstate").Hash -ne $hash) { throw 'State identity changed on rollback.' }
    $blocked = $false
    try { Restore-LegacyArchive $source $archive } catch { $blocked = $_.Exception.Message -match 'overwrite' }
    if (!$blocked) { throw 'Restore overwrote existing data.' }
    'PASS: inactive migration, byte-for-byte rollback, and overwrite guard.'
} finally {
    $resolved = (Get-Item -LiteralPath $folder).FullName
    if ($resolved -ceq $folder) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
