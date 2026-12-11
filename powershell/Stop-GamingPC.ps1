#Requires -Version 7.0
[CmdletBinding(SupportsShouldProcess, ConfirmImpact='Medium')]
param([ValidatePattern('^[a-f0-9]{8}$')][string]$RunId)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Common.ps1')
if (!$RunId) {
    try { $context = Get-GamingContext -ActiveOnly } catch { $context = Get-GamingContext }
} else { $context = Get-GamingContext $RunId }
if ($context.Phase -notin 'WINNER','START','CLEAN','SESSION_CLEAN') { throw 'This run has no deployment to destroy.' }
if ($context.Manifest.gameDisk) {
    Get-GamingDiskNotice $context.Manifest.gameDisk.name $context.Manifest.gameDisk.id | Write-Warning
}
if ($PSCmdlet.ShouldProcess($context.Candidate.name, 'Destroy gaming session and verify Terraform and cloud cleanup')) {
    & $GamingRunner -StopWinner -RunId $context.RunId -ApprovedManifestHash $context.ManifestHash
}
