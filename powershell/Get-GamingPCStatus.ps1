#Requires -Version 7.0
[CmdletBinding()]
param([ValidatePattern('^[a-f0-9]{8}$')][string]$RunId)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GamingPC.Common.ps1')
if (!$RunId) {
    try { $context = Get-GamingContext -ActiveOnly } catch { $context = Get-GamingContext }
} else { $context = Get-GamingContext $RunId }
Get-GamingStatus $context
