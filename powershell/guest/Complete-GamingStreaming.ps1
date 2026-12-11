#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Enroll')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Enroll')][switch]$EnrollTailscale,
    [Parameter(Mandatory, ParameterSetName = 'Handoff')][switch]$ConsoleHandoff,
    [Parameter(Mandatory, ParameterSetName='Library')][switch]$LibraryOnly
)

function Test-GamingRdpHandoffSession([int]$SessionId, [scriptblock]$Query = {
    & "$env:windir\System32\query.exe" session
}) {
    if ($SessionId -le 0) { return $false }
    $ErrorActionPreference = 'Continue'
    $sessions = & $Query 2>&1
    if ($LASTEXITCODE -ne 0) { return $false }
    return [bool]($sessions -match "^\s*>?\s*rdp-tcp#\d+\s+.+?\s+$SessionId\s+Active\b")
}

if ($LibraryOnly) { return }
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if (!([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this helper from elevated Windows PowerShell inside the VM.'
}
if ($ConsoleHandoff) {
    $sessionId = (Get-Process -Id $PID).SessionId
    if (!(Test-GamingRdpHandoffSession $sessionId)) {
        throw 'The current PowerShell process must belong to an active RDP session.'
    }
    & "$env:windir\System32\tscon.exe" $sessionId /dest:console
    if ($LASTEXITCODE) { throw 'Console handoff failed. Keep IAP RDP available for recovery.' }
    return
}

$tailscale = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
if (!(Test-Path -LiteralPath $tailscale)) { throw 'Wait for the Tailscale installer to finish.' }
$status = & {
    $ErrorActionPreference = 'Continue'
    & $tailscale status --json 2>$null
} | ConvertFrom-Json
if ($status.BackendState -eq 'Running') { return }
if ($status.BackendState -ne 'NeedsLogin') {
    throw 'Tailscale must be waiting for login before enrollment. Check its status inside the VM.'
}
$name = Invoke-RestMethod 'http://metadata.google.internal/computeMetadata/v1/instance/name' -Headers @{ 'Metadata-Flavor' = 'Google' } -TimeoutSec 5
if ($name -notmatch '^gcp-cloud-gaming-f[a-f0-9]{8}-\d+$') { throw 'Unexpected gaming instance name.' }

# Keep the auth key out of the command line. The directory is scoped to Administrators and SYSTEM.
$root = Join-Path $env:ProgramData "CloudGaming-enroll-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -Path $root -ItemType Directory
$file = Join-Path $root 'auth'
$key = $null
$plain = [IntPtr]::Zero
try {
    & icacls.exe $root /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' *> $null
    if ($LASTEXITCODE) { throw 'Could not protect the enrollment directory.' }
    $key = Read-Host 'Enter a one-time, short-lived ephemeral Tailscale auth key' -AsSecureString
    if (!$key.Length) { throw 'No auth key was supplied.' }
    $plain = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($key)
    [IO.File]::WriteAllText($file, [Runtime.InteropServices.Marshal]::PtrToStringBSTR($plain))
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($plain)
    $plain = [IntPtr]::Zero
    & {
        $ErrorActionPreference = 'Continue'
        & $tailscale up "--auth-key=file:$file" --unattended "--hostname=$name" --timeout=45s *> $null
    }
    if ($LASTEXITCODE) { throw 'Enrollment failed. Check key expiry, device approval, or use interactive login.' }
} finally {
    if ($plain -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($plain) }
    if ($key) { $key.Dispose() }
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force }
    Remove-Item -LiteralPath $root -Force
}
