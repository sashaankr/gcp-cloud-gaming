#Requires -Version 5.1
param([switch]$Poll, [switch]$LibraryOnly)

function Invoke-Retry([scriptblock]$Action, [int]$Attempts = 3, [int]$DelaySeconds = 8) {
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try { return & $Action } catch {
            if ($attempt -eq $Attempts) { throw }
            Start-Sleep -Seconds ($DelaySeconds * $attempt)
        }
    }
}

function Get-GamingReadiness($Checks, [bool]$Streaming) {
    if (!$Checks.L4 -or !$Checks.Driver -or !$Checks.WDDM -or !$Checks.VwsLicensed -or
        !$Checks.Epic -or !$Checks.RdpPolicies -or !$Checks.Runtimes -or !$Checks.AudioServices) { return 'verifying' }
    if (!$Streaming) { return 'ready' }
    if (!$Checks.SunshineService) { return 'verifying' }
    if (!$Checks.Tailscale) { return 'awaiting-authentication' }
    if (!$Checks.StreamFirewall -or !$Checks.HeadlessProbe) { return 'awaiting-stream-test' }
    return 'ready'
}

function Write-GamingInstallState([string]$Path, $Value) {
    $pending = "$Path.new"
    $Value | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $pending -Encoding UTF8
    if (Test-Path -LiteralPath $Path) {
        # Windows PowerShell 5.1 cannot marshal a null backup path to File.Replace.
        [IO.File]::Replace($pending, $Path, "$Path.previous")
    } else { [IO.File]::Move($pending, $Path) }
}

function Read-GamingInstallState([string]$Path) {
    $saved = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $attempts = @{}
    foreach ($property in $saved.attempts.PSObject.Properties) { $attempts[$property.Name] = $property.Value }
    return @{
        completed = @($saved.completed); stage = $saved.stage; attempts = $attempts;
        boot = $saved.boot; finished = $saved.finished; failed = $saved.failed; streaming = $saved.streaming;
        rebootRequests = [int]$saved.rebootRequests; rebootRequestedUtc = $saved.rebootRequestedUtc; bootstrapStartedUtc = $saved.bootstrapStartedUtc
    }
}

function Get-GamingBootAction($State, [string]$CurrentBoot, [bool]$Polling, [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow) {
    if ($State.failed) { return 'failed' }
    if (!$State.finished) {
        if ($Polling) { return 'report-installing' }
        return 'install'
    }
    if ($CurrentBoot -ne $State.boot) { return 'verify' }
    if ($State.rebootRequestedUtc -and ($Now - [DateTimeOffset]$State.rebootRequestedUtc).TotalMinutes -lt 2) {
        return 'wait-for-reboot'
    }
    if ($State.rebootRequests -ge 2) { return 'reboot-failed' }
    if ($Polling) { return 'wait-for-reboot' }
    return 'request-reboot'
}

function Request-GamingReboot([string]$Path, $State, [scriptblock]$Restart = { Restart-Computer -Force }) {
    $State.rebootRequests = [int]$State.rebootRequests + 1
    $State.rebootRequestedUtc = [DateTimeOffset]::UtcNow.ToString('o')
    Write-GamingInstallState $Path $State
    & $Restart
}

function Test-GamingAudioServices {
    foreach ($name in 'AudioEndpointBuilder', 'Audiosrv') {
        $service = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (!$service -or $service.StartType -ne 'Automatic' -or $service.Status -ne 'Running') {
            return $false
        }
    }
    return $true
}

function Enable-GamingAudioServices {
    foreach ($name in 'AudioEndpointBuilder', 'Audiosrv') {
        $service = Get-Service -Name $name -ErrorAction Stop
        if ($service.StartType -ne 'Automatic') {
            Set-Service -Name $name -StartupType Automatic -ErrorAction Stop
        }
        if ($service.Status -ne 'Running') {
            Start-Service -Name $name -ErrorAction Stop
        }
    }
    if (!(Test-GamingAudioServices)) { throw 'Windows audio services are not automatic and running.' }
}

function Test-GamingConsoleSession([scriptblock]$Query = { quser.exe }) {
    # Windows PowerShell can turn native stderr into a terminating error when nobody is signed in.
    $ErrorActionPreference = 'Continue'
    $sessions = (& $Query 2>&1) -join [Environment]::NewLine
    if ($LASTEXITCODE -ne 0) { return $false }
    return ($sessions -match '(?im)^.*\sconsole\s+\d+\s+Active\b') -and
        ($sessions -notmatch '(?im)\brdp-tcp#\d+\s+\d+\s+Active\b')
}

function Test-GamingRenderEndpoint {
    $render = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render'
    foreach ($endpoint in Get-ChildItem -LiteralPath $render -ErrorAction SilentlyContinue) {
        $state = Get-ItemPropertyValue -LiteralPath $endpoint.PSPath -Name DeviceState -ErrorAction SilentlyContinue
        if ($state -ne 1) { continue }
        $properties = Get-ItemProperty -LiteralPath (Join-Path $endpoint.PSPath 'Properties') -ErrorAction SilentlyContinue
        # PKEY_Device_FriendlyName and PKEY_Device_DeviceDesc.
        $names = $properties.'{a45c254e-df1c-4efd-8020-67d146a850e0},14', $properties.'{a45c254e-df1c-4efd-8020-67d146a850e0},2'
        if (($names -join ' ').Trim() -and ($names -join ' ') -notmatch '(?i)remote audio|remote desktop|rdp audio') {
            return $true
        }
    }
    return $false
}

if ($LibraryOnly) { return }
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Join-Path $env:ProgramData 'CloudGaming'
$logDir = Join-Path $root 'logs'
New-Item -ItemType Directory -Path $root -Force | Out-Null
& icacls.exe $root /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE) { throw 'Could not secure bootstrap files.' }
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$statePath = Join-Path $root 'install-state.json'
$bootstrapPath = Join-Path $root 'Initialize-GamingPC.ps1'
$metadata = 'http://metadata.google.internal/computeMetadata/v1/instance'
$googleHeader = @{ 'Metadata-Flavor' = 'Google' }
$terminalPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'
$rdpValues = 'bEnumerateHWBeforeSW', 'AVCHardwareEncodePreferred', 'AVC444ModePreferred'
$sunshine = Join-Path $env:ProgramFiles 'Sunshine'
$tailExe = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
$state = $null

function Write-GamingStatus([string]$Phase, [string]$Step, $Checks = $null, [string]$TailIp = '') {
    $payload = [ordered]@{
        version = 1; phase = $Phase; step = $Step; updatedUtc = [DateTime]::UtcNow.ToString('o')
        checks = $Checks; tailscaleIPv4 = $TailIp; bootstrapStartedUtc = $state.bootstrapStartedUtc
    } | ConvertTo-Json -Compress -Depth 5
    # Never publish credentials, device keys, pairing PINs, or auth URLs.
    $payload | Set-Content -LiteralPath (Join-Path $root 'status.json') -Encoding UTF8
    try {
        Invoke-RestMethod -Uri "$metadata/guest-attributes/gaming/status" -Headers $googleHeader -Method Put -ContentType 'text/plain' -Body $payload -TimeoutSec 8 | Out-Null
    } catch { Write-Warning 'Guest status could not be published. See the local status file.' }
}

function Save-InstallState {
    Write-GamingInstallState $statePath $state
}

function Get-Installer([string]$Url, [string]$Name, [string]$Publisher, [string]$Sha256) {
    if (!$Publisher -and !$Sha256) { throw 'An installer requires a trusted signer or pinned checksum.' }
    $path = Join-Path $root $Name
    if (!(Test-Path -LiteralPath $path)) {
        try {
            Invoke-WebRequest -Uri $Url -UseBasicParsing -OutFile "$path.download" -TimeoutSec 480
            Move-Item -LiteralPath "$path.download" -Destination $path -Force
        } finally { Remove-Item -LiteralPath "$path.download" -ErrorAction SilentlyContinue }
    }
    $valid = $true
    if ($Sha256) { $valid = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $Sha256 }
    if ($Publisher) {
        $sig = Get-AuthenticodeSignature -LiteralPath $path
        $valid = $valid -and $sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match $Publisher
    }
    if (!$valid) {
        Remove-Item -LiteralPath $path -Force
        throw "Integrity check failed for $Name."
    }
    return $path
}

function Start-Installer([string]$Path, [string]$Arguments, [string]$OutputLog) {
    $start = @{ FilePath = $Path; ArgumentList = $Arguments; PassThru = $true; WindowStyle = 'Hidden' }
    if ($OutputLog) {
        $start.RedirectStandardOutput = $OutputLog
        $start.RedirectStandardError = "$OutputLog.err"
    }
    $process = Start-Process @start
    if (!$process.WaitForExit(900000)) {
        & taskkill.exe /PID $process.Id /T /F | Out-Null
        if ($LASTEXITCODE -and !$process.HasExited) { throw 'Timed-out installer is still running.' }
        throw 'Installer timed out.'
    }
    if ($process.ExitCode -notin @(0, 3010, 1641)) { throw "Installer returned $($process.ExitCode)." }
}

function Install-Msi([string]$Path, [string]$Name, [string]$Properties = '') {
    $log = Join-Path $logDir "$Name.msi.log"
    Start-Installer msiexec.exe "/i ""$Path"" /qn /norestart /l*v ""$log"" $Properties"
}

function Get-NvidiaSmi {
    @("$env:windir\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

function Get-EpicLauncherExecutable {
    foreach ($base in $env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')) {
        if (!$base) { continue }
        $path = Join-Path $base 'Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe'
        $launcher = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($launcher -and !$launcher.PSIsContainer) { return $launcher }
    }
}

function Test-VcRuntime([string]$Architecture) {
    foreach ($registry in 'HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node') {
        $key = "$registry\Microsoft\VisualStudio\14.0\VC\Runtimes\$Architecture"
        if ((Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).Installed -eq 1) { return $true }
    }
    return $false
}

function Test-DirectXRuntime {
    foreach ($folder in 'System32', 'SysWOW64') {
        foreach ($file in 'd3dx9_43.dll', 'XAudio2_7.dll') {
            if (!(Test-Path -LiteralPath "$env:windir\$folder\$file")) { return $false }
        }
    }
    return $true
}

function Set-StreamingFirewall([string]$TailIp) {
    $program = Join-Path $sunshine 'sunshine.exe'
    $managed = 'CloudGaming-Sunshine-TCP', 'CloudGaming-Sunshine-UDP'
    # Disable broad inbound allow rules installed by Sunshine. GCP also exposes no streaming ports.
    $broad = @(
        Get-NetFirewallRule -Direction Inbound | Where-Object DisplayName -like '*Sunshine*'
        Get-NetFirewallApplicationFilter -Program $program -ErrorAction SilentlyContinue |
            Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object Direction -eq Inbound
    ) | Where-Object { $_.Name -notin $managed -and $_.Action -eq 'Allow' -and $_.Enabled -eq 'True' } |
        Sort-Object Name -Unique
    $broad | Disable-NetFirewallRule
    $interface = if ($TailIp) { Get-NetIPAddress -IPAddress $TailIp -ErrorAction SilentlyContinue | Select-Object -First 1 }
    $rules = @(Get-NetFirewallRule -Name $managed -ErrorAction SilentlyContinue)
    if (!$interface) {
        $rules | Remove-NetFirewallRule
        return $false
    }
    $rdpBlock = Get-NetFirewallRule -Name 'CloudGaming-BlockTailnetRDP' -ErrorAction SilentlyContinue
    if (!$rdpBlock -or ($rdpBlock | Get-NetFirewallInterfaceFilter).InterfaceAlias -ne $interface.InterfaceAlias) {
        $rdpBlock | Remove-NetFirewallRule
        New-NetFirewallRule -Name 'CloudGaming-BlockTailnetRDP' -DisplayName 'Block RDP over Tailscale' -Direction Inbound -Action Block -Protocol TCP -LocalPort 3389 -InterfaceAlias $interface.InterfaceAlias -Profile Any | Out-Null
    }
    $bindings = $rules | Get-NetFirewallInterfaceFilter
    $addresses = $rules | Get-NetFirewallAddressFilter
    if ($rules.Count -ne 2 -or ($bindings | Where-Object { $_.InterfaceAlias -ne $interface.InterfaceAlias }) -or
        ($addresses | Where-Object { $_.LocalAddress -ne $TailIp -or $_.RemoteAddress -ne '100.64.0.0/10' })) {
        $rules | Remove-NetFirewallRule
        $scope = @{
            Direction = 'Inbound'; Action = 'Allow'; Program = $program; InterfaceAlias = $interface.InterfaceAlias
            LocalAddress = $TailIp; RemoteAddress = '100.64.0.0/10'; Profile = 'Any'
        }
        New-NetFirewallRule @scope -Name $managed[0] -DisplayName 'Cloud Gaming Sunshine TCP' -Protocol TCP -LocalPort 47984,47989,48010 | Out-Null
        New-NetFirewallRule @scope -Name $managed[1] -DisplayName 'Cloud Gaming Sunshine UDP' -Protocol UDP -LocalPort 47998,47999,48000,48002,48010 | Out-Null
    }
    return $true
}

function Get-VerifiedTailIp {
    if (!(Test-Path -LiteralPath $tailExe)) { return }
    $value = & $tailExe status --json 2>$null
    if ($LASTEXITCODE -or !$value) { return }
    $info = ($value -join [Environment]::NewLine) | ConvertFrom-Json
    if ($info.BackendState -ne 'Running' -or !$info.Self.Online) { return }
    foreach ($ip in @($info.TailscaleIPs)) {
        if ($ip -match '^100\.(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.\d{1,3}\.\d{1,3}$' -and
            (Get-NetIPAddress -IPAddress $ip -ErrorAction SilentlyContinue)) { return $ip }
    }
}

function Publish-Readiness([bool]$Streaming) {
    $smi = Get-NvidiaSmi
    $gpu = ''
    $license = ''
    if ($smi) {
        $gpu = (& $smi '--query-gpu=name,driver_version,driver_model.current,display_active' '--format=csv,noheader' 2>$null) -join ''
        if ($LASTEXITCODE) { $gpu = '' }
        $license = (& $smi -q 2>$null) -join [Environment]::NewLine
    }
    $policy = Get-ItemProperty -LiteralPath $terminalPolicy -ErrorAction SilentlyContinue
    $epicLauncher = Get-EpicLauncherExecutable
    $epicLegacyVersion = $epicLauncher.VersionInfo.FileVersion
    if ($epicLegacyVersion -notmatch '^\d+(?:\.\d+){1,3}$') { $epicLegacyVersion = $null }
    $checks = [ordered]@{
        L4 = $gpu -match '(?i)(^|,\s*)NVIDIA L4(?:,|\s)'
        Driver = $gpu -match '\b\d{3}\.\d+\b'
        WDDM = $gpu -match '\bWDDM\b'
        VwsLicensed = $license -match '(?im)License Status\s*:\s*Licensed\b'
        Epic = [bool]$epicLauncher
        EpicLegacyFileVersion = $epicLegacyVersion
        RdpPolicies = (@($rdpValues | Where-Object { $policy.$_ -eq 1 }).Count -eq 3)
        AudioServices = Test-GamingAudioServices
        Runtimes = (Test-VcRuntime x64) -and (Test-VcRuntime x86) -and (Test-DirectXRuntime)
        SunshineService = $null; Tailscale = $null; StreamFirewall = $null; HeadlessProbe = $null
        ConsoleSession = $null; ConsoleAudioEndpoint = $null
        GpuDisplayActive = $null; SunshineNvencDetected = $null; SunshineDisplayOrEncoderError = $null
    }
    $tailIp = ''
    if ($Streaming) {
        $tailIp = Get-VerifiedTailIp
        $checks.Tailscale = [bool]$tailIp
        $checks.StreamFirewall = Set-StreamingFirewall $tailIp
        $checks.SunshineService = (Get-Service -Name SunshineService -ErrorAction SilentlyContinue).Status -eq 'Running'
        $sunLog = Join-Path $sunshine 'config\sunshine.log'
        $logs = (Get-Content -LiteralPath $sunLog -Tail 250 -ErrorAction SilentlyContinue) -join [Environment]::NewLine
        # Preliminary probe. Moonlight Desktop streaming with RDP disconnected is the end-to-end test.
        $checks.ConsoleSession = Test-GamingConsoleSession
        if ($checks.ConsoleSession) { $checks.ConsoleAudioEndpoint = Test-GamingRenderEndpoint }
        $checks.GpuDisplayActive = $gpu -match ',\s*Enabled\s*$'
        $checks.SunshineNvencDetected = $logs -match '(?i)Found H\.264 encoder: h264_nvenc'
        $checks.SunshineDisplayOrEncoderError = $logs -match '(?i)Unable to find (?:a )?(?:display|working encoder)|No display'
        $checks.HeadlessProbe = $checks.ConsoleSession -and $checks.GpuDisplayActive -and
            $checks.SunshineNvencDetected -and !$checks.SunshineDisplayOrEncoderError
    }
    Write-GamingStatus (Get-GamingReadiness $checks $Streaming) 'readiness' $checks $tailIp
}

function Invoke-InstallStep([string]$Name, [scriptblock]$Action) {
    if ($Name -in @($state.completed)) { return }
    $state.stage = $Name
    Write-GamingStatus 'installing' $Name
    # Persist attempts before invoking each installer, so rebooting cannot reset the budget.
    while ($true) {
        $attempt = [int]$state.attempts[$Name]
        if ($attempt -ge 3) { throw "$Name exhausted its retry budget." }
        $state.attempts[$Name] = $attempt + 1
        Save-InstallState
        try {
            & $Action
            $state.completed = @($state.completed) + $Name
            Save-InstallState
            return
        } catch {
            Write-Warning "$Name attempt $($attempt + 1) failed: $($_.Exception.Message)"
            if ($attempt -ge 2) { throw }
            Start-Sleep -Seconds (8 * ($attempt + 1))
        }
    }
}

$mutex = [Threading.Mutex]::new($false, 'Global\CloudGamingBootstrap')
$held = $false
$transcript = $false
try {
    try { $held = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
    if (!$held) { return }
    if (!$Poll) { Start-Transcript -Path (Join-Path $logDir 'bootstrap.log') -Append | Out-Null; $transcript = $true }
    if (Test-Path -LiteralPath $statePath) {
        $state = Read-GamingInstallState $statePath
    } elseif (!$Poll) {
        $streaming = (Invoke-Retry { Invoke-RestMethod "$metadata/attributes/gaming-streaming" -Headers $googleHeader -TimeoutSec 8 }) -eq 'true'
        $state = @{ completed = @(); stage = 'initializing'; attempts = @{}; boot = ''; finished = $false; failed = $false; streaming = $streaming; rebootRequests = 0; rebootRequestedUtc = '' }
        Save-InstallState
    }
    if (!$state) { return }
    if (!$Poll) {
        $state.bootstrapStartedUtc = [DateTimeOffset]::UtcNow.ToString('o')
        Save-InstallState
    }
    $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToUniversalTime().ToString('o')
    switch (Get-GamingBootAction $state $boot $Poll) {
        'failed' { Write-GamingStatus 'failed' $state.stage; return }
        'report-installing' { Write-GamingStatus 'installing' $state.stage; return }
        'verify' { Publish-Readiness $state.streaming; return }
        'wait-for-reboot' { Write-GamingStatus 'rebooting' 'driver-and-policy'; return }
        'request-reboot' {
            Write-GamingStatus 'rebooting' 'driver-and-policy'
            Request-GamingReboot $statePath $state
            return
        }
        'reboot-failed' { Write-GamingStatus 'failed' 'reboot-exhausted'; return }
    }

    if ($PSCommandPath -ne $bootstrapPath) { Copy-Item -LiteralPath $PSCommandPath -Destination $bootstrapPath -Force }
    $action = New-ScheduledTaskAction -Execute "$PSHOME\powershell.exe" -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File ""$bootstrapPath"" -Poll"
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1) -RepetitionDuration (New-TimeSpan -Days 1)
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName 'CloudGamingReadiness' -Action $action -Trigger $trigger -Settings $settings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null

    $diskHelper = '__CLOUD_GAMING_DISK_HELPER__'
    if ($diskHelper -and !$diskHelper.StartsWith('__')) {
        Invoke-InstallStep 'game-disk-helper' {
            [IO.File]::WriteAllBytes((Join-Path $root 'Mount-GamingDisk.ps1'), [Convert]::FromBase64String($diskHelper))
        }
    }
    Invoke-InstallStep 'nvidia-grid' {
        if (!(Get-NvidiaSmi)) {
            $url = 'https://raw.githubusercontent.com/GoogleCloudPlatform/compute-gpu-installation/9a05b735a56c45d87788720ed18ccca7205d224b/windows/install_gpu_driver.ps1'
            $gpuScript = Get-Installer $url 'install_gpu_driver.ps1' '' 'EBEE3A513540B4CC91ABC4E64853A4E5FA00A6F57402EE277626312EB8D16E9F'
            Start-Installer "$PSHOME\powershell.exe" "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File ""$gpuScript""" (Join-Path $logDir 'nvidia-grid.log')
            if (!(Get-NvidiaSmi)) { throw 'Google GRID script did not install nvidia-smi.' }
        }
    }
    foreach ($arch in 'x64', 'x86') {
        Invoke-InstallStep "visual-cpp-$arch" {
            if (!(Test-VcRuntime $arch)) {
                $vc = Get-Installer "https://aka.ms/vc14/vc_redist.$arch.exe" "vc-$arch.exe" 'CN=Microsoft Corporation(?:,|$)'
                $log = Join-Path $logDir "vc-$arch.log"
                Start-Installer $vc "/install /quiet /norestart /log ""$log"""
            }
        }
    }
    Invoke-InstallStep 'directx' {
        if (!(Test-DirectXRuntime)) {
            $url = 'https://download.microsoft.com/download/8/4/a/84a35bf1-dafe-4ae8-82af-ad2ae20b6b14/directx_Jun2010_redist.exe'
            $installer = Get-Installer $url 'directx.exe' 'CN=Microsoft Corporation(?:,|$)'
            $unpack = Join-Path $root 'directx'
            New-Item -ItemType Directory -Path $unpack -Force | Out-Null
            Start-Installer $installer "/Q /T:""$unpack"""
            Start-Installer (Join-Path $unpack 'DXSETUP.exe') '/silent'
            if (!(Test-DirectXRuntime)) { throw 'Legacy DirectX libraries are missing.' }
        }
    }
    Invoke-InstallStep 'epic' {
        if (!(Get-EpicLauncherExecutable)) {
            # Epic publishes this MSI as the legacy launcher. Preview uses a separate EXE.
            $url = 'https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncherInstaller.msi'
            $epic = Get-Installer $url 'epic.msi' 'CN=Epic Games Inc\.?(?:,|$)|CN="Epic Games Inc\.?"'
            Install-Msi $epic 'epic' 'SHOULD_RUN_LAUNCHER=0'
            if (!(Get-EpicLauncherExecutable)) { throw 'Epic Launcher executable not detected after installation.' }
        }
    }
    Invoke-InstallStep 'windows-audio' { Enable-GamingAudioServices }
    Invoke-InstallStep 'rdp-policies' {
        if (!(Get-NetFirewallRule -Name 'CloudGaming-IAP-RDP' -ErrorAction SilentlyContinue)) {
            New-NetFirewallRule -Name 'CloudGaming-IAP-RDP' -DisplayName 'Allow RDP from Google IAP' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 3389 -RemoteAddress '35.235.240.0/20' -Profile Any | Out-Null
        }
        # Replace the stock Windows RDP allow rules before Tailscale can be authenticated.
        Get-NetFirewallRule -Name 'RemoteDesktop-*' -ErrorAction SilentlyContinue |
            Where-Object { $_.Direction -eq 'Inbound' -and $_.Action -eq 'Allow' } | Disable-NetFirewallRule
        New-Item -Path $terminalPolicy -Force | Out-Null
        foreach ($value in $rdpValues) {
            New-ItemProperty -LiteralPath $terminalPolicy -Name $value -Value 1 -PropertyType DWord -Force | Out-Null
        }
    }
    if ($state.streaming) {
        Invoke-InstallStep 'streaming-helper' {
            $helperBytes = [Convert]::FromBase64String('__CLOUD_GAMING_STREAM_HELPER__')
            [IO.File]::WriteAllBytes((Join-Path $root 'Complete-GamingStreaming.ps1'), $helperBytes)
        }
        Invoke-InstallStep 'tailscale' {
            if (!(Test-Path -LiteralPath $tailExe)) {
                $url = 'https://pkgs.tailscale.com/stable/tailscale-setup-latest-amd64.msi'
                $tailscale = Get-Installer $url 'tailscale.msi' 'CN=Tailscale Inc\.?(?:,|$)|CN="Tailscale Inc\.?"'
                Install-Msi $tailscale 'tailscale' 'TS_NOLAUNCH=1'
            }
        }
        Invoke-InstallStep 'sunshine' {
            if (!(Get-Service -Name SunshineService -ErrorAction SilentlyContinue)) {
                $url = 'https://github.com/SunshineStream/Sunshine/releases/download/v2026.914.233613/Sunshine-Windows-AMD64-installer.msi'
                $sun = Get-Installer $url 'sunshine.msi' '' '1d7fed8beecd5889dc7ff14cf9f42d6d38f37c3066c13c6c2a5f4e91847e0ccf'
                Install-Msi $sun 'sunshine'
            }
            if ((Get-Service -Name SunshineService).Status -ne 'Stopped') { Stop-Service -Name SunshineService -Force }
            Set-StreamingFirewall '' | Out-Null
            $folder = Join-Path $sunshine 'config'
            New-Item -ItemType Directory -Path $folder -Force | Out-Null
            @('encoder = nvenc', 'hevc_mode = 0', 'av1_mode = 0', 'upnp = disabled',
                'origin_web_ui_allowed = pc', 'address_family = ipv4', 'dd_configuration_option = ensure_active',
                'dd_resolution_option = auto', 'dd_refresh_rate_option = auto', 'install_steam_audio_drivers = disabled') |
                Set-Content -LiteralPath (Join-Path $folder 'sunshine.conf') -Encoding ASCII
            Set-Service -Name SunshineService -StartupType Automatic
        }
    }
    $state.boot = $boot
    $state.finished = $true
    $state.stage = 'driver-and-policy'
    Save-InstallState
    Write-GamingStatus 'rebooting' $state.stage
    Request-GamingReboot $statePath $state
} catch {
    if (!$Poll -and $state -and !$state.finished) {
        $state.failed = $true
        try { Save-InstallState }
        catch { Write-Warning "Unable to save failure state: $($_.Exception.Message)" }
        Write-GamingStatus 'failed' $state.stage
    }
    Write-Error $_
} finally {
    if ($transcript) { Stop-Transcript | Out-Null }
    if ($held) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
