#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Create','Delete')][string]$Action,
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]+$')][string]$Project,
    [Parameter(Mandatory)][ValidatePattern('^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$')][string]$Name,
    [ValidatePattern('^\d+$')][string]$DiskId,
    [ValidatePattern('^[a-fA-F0-9]{64}$')][string]$ApprovedPlanHash
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Disk.ps1')
if (($Action -eq 'Delete') -ne [bool]$DiskId) { throw 'Delete requires the exact numeric disk ID. Create takes no ID.' }
if ($env:TF_DATA_DIR -or (Get-ChildItem Env:TF_CLI_ARGS* -ErrorAction SilentlyContinue)) { throw 'Clear Terraform CLI overrides.' }
$root = Join-Path $PSScriptRoot ".terraform-game-disks/$Project/$Name"
$sessionRoot = Join-Path $PSScriptRoot '.terraform-fallback'
$plan = Join-Path $root 'reviewed.tfplan'
$operation = if ($Action -eq 'Create') { 'create' } else { 'delete' }
$variables = "-var=project_id=$Project", "-var=name=$Name"
$priorToken = $env:GOOGLE_OAUTH_ACCESS_TOKEN
$lock = $null
if ($ApprovedPlanHash) {
    if ((Get-FileHash -LiteralPath $plan).Hash -ne $ApprovedPlanHash) { throw 'Saved disk plan hash does not match approval.' }
    $expected = "APPROVE $Action $Name"
    if ((Read-Host "Enter $expected to apply the reviewed disk plan") -cne $expected) { return }
}
function Invoke-DiskTerraform([string[]]$Arguments) {
    $result = & terraform "-chdir=$root" @Arguments
    if ($LASTEXITCODE) { throw "Game disk terraform $($Arguments[0]) failed." }
    $result
}
function Assert-DiskPlan {
    $json = Invoke-DiskTerraform @('show','-json','reviewed.tfplan') | ConvertFrom-Json -Depth 100
    $changes = @($json.resource_changes | Where-Object mode -eq 'managed')
    if ($changes.Count -ne 1 -or $changes[0].address -ne 'google_compute_disk.library' -or
        ($changes[0].change.actions -join ',') -ne $operation) { throw 'Expected only the approved single-disk operation.' }
    $disk = if ($Action -eq 'Create') { $changes[0].change.after } else { $changes[0].change.before }
    if ($disk.project -ne $Project -or $disk.name -ne $Name -or $disk.zone -ne 'asia-southeast1-c' -or
        $disk.type -ne 'pd-balanced' -or $disk.size -ne 20 -or $disk.labels.purpose -ne 'cloud-gaming-library' -or
        ($Action -eq 'Delete' -and [string]$disk.disk_id -ne $DiskId)) { throw 'Saved disk plan identity mismatch.' }
}
function Read-DiskInventory {
    $response = & gcloud.cmd compute disks list "--project=$Project" "--filter=name=$Name" '--format=json'
    if ($LASTEXITCODE) { throw 'Could not query disk inventory.' }
    ($response -join "`n") | ConvertFrom-Json | Where-Object name -ceq $Name
}
function Assert-DiskPreflight {
    $inventory = @(Read-DiskInventory)
    if ($Action -eq 'Delete') {
        if ($inventory.Count -ne 1) { throw 'Expected exactly one disk with this name in the project.' }
        Assert-GamingDiskIdentity $inventory[0] $Project $Name $DiskId -Detached
        if ((Invoke-DiskTerraform @('output','-raw','disk_id')) -ne $DiskId) { throw 'This root does not own the approved disk ID.' }
    } elseif ($inventory.Count) { throw 'A disk already exists with this name. Creation stopped.' }
}
try {
    $null = New-Item -ItemType Directory -Path $sessionRoot,$root -Force
    $lock = [IO.File]::Open((Join-Path $sessionRoot 'execution.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $token = & gcloud.cmd auth print-access-token
    if ($LASTEXITCODE -or !$token) { throw 'Google Cloud authentication failed.' }
    $env:GOOGLE_OAUTH_ACCESS_TOKEN = $token
    Assert-DiskPreflight
    if (!$ApprovedPlanHash) {
        foreach ($file in 'main.tf','versions.tf','.terraform.lock.hcl') {
            Copy-Item -LiteralPath (Join-Path "$PSScriptRoot/game-disk" $file) -Destination $root -Force
        }
        Invoke-DiskTerraform @('init','-input=false','-lockfile=readonly') | Out-Null
        $planArgs = @('plan','-input=false','-no-color')
        if ($Action -eq 'Delete') {
            # Stage the unlocked configuration without owning state. The canonical root remains guarded.
            $stage = Join-Path $root ('delete-review-' + [guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $stage
            foreach ($file in 'versions.tf','.terraform.lock.hcl') {
                Copy-Item -LiteralPath (Join-Path $root $file) -Destination $stage
            }
            $guarded = Get-Content -LiteralPath (Join-Path $root 'main.tf') -Raw
            $unlocked = $guarded.Replace('prevent_destroy = true', 'prevent_destroy = false')
            if ($unlocked -eq $guarded) { throw 'Expected a guarded disk root.' }
            Set-Content -LiteralPath (Join-Path $stage 'main.tf') -Value $unlocked
            try {
                $env:TF_DATA_DIR = Join-Path $root '.terraform'
                & terraform "-chdir=$stage" @planArgs "-out=$plan" @variables -destroy "-state=$root/terraform.tfstate" | Out-Null
                if ($LASTEXITCODE) { throw 'Could not prepare the isolated deletion plan.' }
            } finally {
                Remove-Item Env:TF_DATA_DIR -ErrorAction SilentlyContinue
            }
        } else { Invoke-DiskTerraform ($planArgs + '-out=reviewed.tfplan' + $variables) | Out-Null }
        Assert-DiskPlan
        Invoke-DiskTerraform @('show','-no-color','reviewed.tfplan')
        "Saved plan SHA-256: $((Get-FileHash -LiteralPath $plan).Hash)"
        Get-GamingDiskNotice $Name $DiskId
        return
    }
    if ((Get-FileHash -LiteralPath $plan).Hash -ne $ApprovedPlanHash) { throw 'Saved disk plan hash does not match approval.' }
    Assert-DiskPlan
    Assert-DiskPreflight
    Invoke-DiskTerraform @('apply','-input=false','-no-color','reviewed.tfplan')
    $remaining = @(Read-DiskInventory)
    if ($Action -eq 'Create') {
        $createdId = Invoke-DiskTerraform @('output','-raw','disk_id')
        if ($remaining.Count -ne 1) { throw 'Could not verify the created disk.' }
        Assert-GamingDiskIdentity $remaining[0] $Project $Name $createdId -Detached
        Get-GamingDiskNotice $Name $createdId
    } elseif ($remaining.Count -or @(Invoke-DiskTerraform @('state','list')).Count) {
        throw 'Disk deletion could not be verified.'
    } else { "Retained disk $Name was deleted and state is empty." }
} finally {
    if ($lock) { $lock.Dispose() }
    $env:GOOGLE_OAUTH_ACCESS_TOKEN = $priorToken
}
