#Requires -Version 7.0
param([Parameter(Mandatory)][string]$JobDirectory)
$ErrorActionPreference = 'Stop'
$worker = Join-Path $PSScriptRoot 'Invoke-GamingDashboardWorker.ps1'
try {
    $process = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -WindowStyle Hidden -PassThru `
        -ArgumentList "-NoProfile -NonInteractive -File `"$worker`" -JobDirectory `"$JobDirectory`""
    [Console]::WriteLine((@{ pid = $process.Id } | ConvertTo-Json -Compress))
} catch {
    [Console]::Error.WriteLine('worker-launch-failed')
    exit 1
}
