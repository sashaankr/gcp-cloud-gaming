#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path ([IO.Path]::GetTempPath()) ("gaming-disk-wrapper-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $scratch
$null = New-Item -ItemType Directory -Path "$scratch/powershell","$scratch/terraform"
$env:CLOUD_GAMING_RUNTIME_ROOT = $scratch
Copy-Item -LiteralPath (Join-Path $repo 'powershell/GamingPC.Runtime.ps1'),(Join-Path $repo 'powershell/Manage-GamingDisk.ps1'),(Join-Path $repo 'powershell/GamingPC.Disk.ps1') -Destination "$scratch/powershell"
Copy-Item -LiteralPath (Join-Path $repo 'terraform/game-disk') -Destination "$scratch/terraform" -Recurse
$scriptPath = Join-Path $scratch 'powershell/Manage-GamingDisk.ps1'
$project = 'mock-project'
$name = 'gcp-cloud-gaming-library-fixture'
$source = "projects/$project/zones/asia-southeast1-c/disks/$name"
$stateRoot = Join-Path $scratch "game-disks/$project/$name"
$plan = Join-Path $stateRoot 'reviewed.tfplan'
$state = Join-Path $stateRoot 'terraform.tfstate'
$global:diskMgmt_cloudId = '111111'
$global:diskMgmt_stateId = '111111'
$global:diskMgmt_planId = '111111'
$global:diskMgmt_imports = 0
$global:diskMgmt_applies = 0
$global:diskMgmt_busy = $false
$global:diskMgmt_extra = $false
$global:diskMgmt_interrupted = $false
$global:diskMgmt_answer = "IMPORT $name 111111"

function Read-Host { $global:diskMgmt_answer }
function gcloud.cmd {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'auth') { return 'test-only' }
    if (($args[0..2] -join ' ') -ne 'compute disks list') { throw 'Unexpected cloud call.' }
    if (!$global:diskMgmt_cloudId) { return '[]' }
    ConvertTo-Json -InputObject @(@{
        id=$global:diskMgmt_cloudId; name=$name; zone='mock/zones/asia-southeast1-c'; selfLink="https://www.googleapis.com/compute/v1/$source"
        sizeGb=20; type='mock/diskTypes/pd-balanced'; status='READY'; labels=@{purpose='cloud-gaming-library'}
        users=if($global:diskMgmt_busy){@('other-vm')}else{@()}
    }) -Depth 6
}
function terraform {
    $global:LASTEXITCODE = 0
    $disk = @{id=$source; disk_id=$global:diskMgmt_stateId; name=$name; project=$project; zone='asia-southeast1-c';
        type='pd-balanced'; size=20; labels=@{purpose='cloud-gaming-library'}}
    switch ($args[1]) {
        'init' {}
        'import' {
            if ($args[-1] -cne $source -or $args[-2] -cne 'google_compute_disk.library') { throw 'Unexpected imported resource.' }
            $global:diskMgmt_imports++
            Set-Content -LiteralPath $state -Value 'mock state'
        }
        'plan' {
            $staged = $args[0].Substring(7)
            if ($staged -eq $stateRoot -or (Get-Content "$staged/main.tf" -Raw) -notmatch 'prevent_destroy = false' -or
                (Get-Content "$stateRoot/main.tf" -Raw) -notmatch 'prevent_destroy = true' -or
                ("-state=$state" -replace '\\','/') -notin ($args -replace '\\','/')) {
                throw 'Deletion was not staged against guarded canonical state.'
            }
            Set-Content -LiteralPath $plan -Value "mock saved deletion $global:diskMgmt_planId"
        }
        'show' {
            if ($args[-1] -eq 'reviewed.tfplan' -and $args[2] -eq '-json') {
                $disk.disk_id = $global:diskMgmt_planId
                $changes = @(@{mode='managed'; address='google_compute_disk.library';change=@{actions=@('delete');before=$disk}})
                if ($global:diskMgmt_extra) { $changes += @{mode='managed';address='google_compute_disk.unexpected';change=@{actions=@('delete');before=$disk}} }
                return @{resource_changes=$changes} | ConvertTo-Json -Depth 12
            }
            if ($args[-1] -eq '-json') {
                return @{values=@{root_module=@{resources=@(@{mode='managed';address='google_compute_disk.library';values=$disk})}}} | ConvertTo-Json -Depth 12
            }
            'mock plan'
        }
        'apply' {
            $global:diskMgmt_applies++
            $global:diskMgmt_cloudId = ''
            if ($global:diskMgmt_interrupted) { $global:LASTEXITCODE = 1 }
        }
        default { throw "Unexpected Terraform command $($args[1])." }
    }
}

function Assert-Failure([scriptblock]$Run, [string]$Reason) {
    try { & $Run | Out-Null } catch {
        if ($_.Exception.Message -match $Reason) { return }
        throw
    }
    throw "Expected failure: $Reason."
}
$common = @{Project=$project;Name=$name;DiskId='111111'}
$global:diskMgmt_cloudId = '222222'
Assert-Failure { & $scriptPath @common -Action Recover } 'does not match'
if ($global:diskMgmt_imports) { throw 'Mismatched disk was imported.' }
$global:diskMgmt_cloudId = '111111'
$global:diskMgmt_busy = $true
Assert-Failure { & $scriptPath @common -Action Recover } 'already has an attachment'
$global:diskMgmt_busy = $false
& $scriptPath @common -Action Recover | Out-Null
if ($global:diskMgmt_imports -ne 1 -or $global:diskMgmt_applies -or !(Test-Path $state)) { throw 'Expected a single import and no apply.' }
Assert-Failure { & $scriptPath @common -Action Recover } 'fresh root'

$global:diskMgmt_stateId = '222222'
Assert-Failure { & $scriptPath @common -Action Delete } 'does not own'
$global:diskMgmt_stateId = '111111'
& $scriptPath @common -Action Delete | Out-Null
$hash = (Get-FileHash -LiteralPath $plan).Hash
$global:diskMgmt_answer = "APPROVE Delete $name"
Assert-Failure { & $scriptPath @common -Action Delete -ApprovedPlanHash ('0' * 64) } 'hash does not match'
$global:diskMgmt_extra = $true
Assert-Failure { & $scriptPath @common -Action Delete -ApprovedPlanHash $hash } 'single-disk operation'
$global:diskMgmt_extra = $false
$global:diskMgmt_planId = '222222'
Assert-Failure { & $scriptPath @common -Action Delete -ApprovedPlanHash $hash } 'plan identity mismatch'
$global:diskMgmt_planId = '111111'
if ($global:diskMgmt_applies) { throw 'An unapproved or mismatched plan was applied.' }

$global:diskMgmt_interrupted = $true
Assert-Failure { & $scriptPath @common -Action Delete -ApprovedPlanHash $hash } 'apply failed'
Assert-Failure { & $scriptPath @common -Action Delete -ApprovedPlanHash $hash } 'exactly one disk'
$global:diskMgmt_cloudId = '333333'
Assert-Failure { & $scriptPath @common -Action Delete -ApprovedPlanHash $hash } 'does not match'
if ($global:diskMgmt_applies -ne 1 -or (Get-Content "$stateRoot/main.tf" -Raw) -notmatch 'prevent_destroy = true') {
    throw 'Interrupted deletion was replayed or left the canonical root unlocked.'
}
'PASS: scoped recovery, stale hash and disk ID rejection, isolated deletion, and interrupted deletion replay protection.'
