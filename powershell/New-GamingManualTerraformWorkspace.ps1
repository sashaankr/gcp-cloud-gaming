#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Runtime.ps1')
Assert-GamingRuntimeMigrated
$root = Initialize-GamingRuntime
$workspace = Join-Path $root 'manual'
if (!(Test-Path -LiteralPath $workspace)) {
    New-Item -ItemType Directory -Path $workspace | Out-Null
    $source = Join-Path (Split-Path -Parent $PSScriptRoot) 'terraform'
    foreach ($file in 'main.tf','providers.tf','versions.tf','variables.tf','outputs.tf','.terraform.lock.hcl','terraform.tfvars.example') {
        Copy-Item -LiteralPath (Join-Path $source $file) -Destination $workspace
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'guest') -Destination $workspace -Recurse
}
$workspace
