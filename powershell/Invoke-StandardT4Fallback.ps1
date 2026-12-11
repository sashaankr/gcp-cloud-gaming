#Requires -Version 7.0
[CmdletBinding(DefaultParameterSetName = 'Plan')]
param(
  [Parameter(Mandatory, ParameterSetName = 'Plan')]
  [ValidatePattern('^[a-z][a-z0-9-]+$')]
  [string]$Project,

  [Parameter(Mandatory, ParameterSetName = 'Plan')]
  [ValidatePattern('^user:[^@\s]+@[^@\s]+$')]
  [string]$IapMember,

  [Parameter(Mandatory, ParameterSetName = 'Plan')]
  [string]$ReviewPath,

  [Parameter(ParameterSetName = 'Plan')]
  [switch]$Structured,

  [Parameter(ParameterSetName = 'Plan')]
  [ValidatePattern('^[a-f0-9]{8}$')]
  [string]$ReviewedRunId,

  [Parameter(ParameterSetName = 'Plan')]
  [ValidateSet('T4', 'L4', 'Gaming')]
  [string]$Profile = 'T4',

  [Parameter(Mandatory, ParameterSetName = 'Apply')]
  [switch]$Apply,

  [Parameter(Mandatory, ParameterSetName = 'Stop')]
  [switch]$StopWinner,

  [Parameter(ParameterSetName = 'Stop')]
  [switch]$RecoverUnstarted,

  [Parameter(ParameterSetName = 'Plan')]
  [ValidateSet('g2-standard-4', 'g2-standard-8')]
  [string]$GamingMachine = 'g2-standard-4',

  [Parameter(ParameterSetName = 'Plan')]
  [ValidateSet('Singapore', 'Taiwan')]
  [string]$PrimaryRegion = 'Singapore',

  [Parameter(ParameterSetName = 'Plan')]
  [ValidateRange(15, 480)]
  [int]$SessionMinutes = 60,

  [Parameter(ParameterSetName = 'Plan')]
  [switch]$EnableStreaming,

  [Parameter(ParameterSetName = 'Plan')]
  [switch]$PrimaryOnly,

  [Parameter(ParameterSetName = 'Plan')]
  [ValidatePattern('^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$')]
  [string]$GameDiskName,

  [Parameter(ParameterSetName = 'Plan')]
  [ValidatePattern('^\d+$')]
  [string]$GameDiskId,

  [Parameter(Mandatory, ParameterSetName = 'Monitor')]
  [switch]$MonitorWinner,

  [Parameter(Mandatory, ParameterSetName = 'Apply')]
  [Parameter(Mandatory, ParameterSetName = 'Monitor')]
  [Parameter(Mandatory, ParameterSetName = 'Stop')]
  [ValidatePattern('^[a-f0-9]{8}$')]
  [string]$RunId,

  [Parameter(Mandatory, ParameterSetName = 'Apply')]
  [Parameter(Mandatory, ParameterSetName = 'Monitor')]
  [Parameter(Mandatory, ParameterSetName = 'Stop')]
  [ValidatePattern('^[a-fA-F0-9]{64}$')]
  [string]$ApprovedManifestHash
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'GamingPC.Runtime.ps1')
. (Join-Path $PSScriptRoot 'GamingPC.Disk.ps1')
Assert-GamingRuntimeMigrated
Initialize-GamingRuntime | Out-Null
$profiles = @{
  T4 = @{
    Zones = @('asia-southeast1-b', 'asia-southeast1-c', 'asia-southeast2-a', 'asia-southeast2-b')
    Machine = 'n1-standard-4'
    Gpu = 'nvidia-tesla-t4-vws'
  }
  L4 = @{
    Zones = @('asia-southeast1-c', 'asia-east1-b')
    Machine = 'g2-standard-4'
    Gpu = 'nvidia-l4-vws'
  }
}
function Set-FallbackProfile {
  if (($GameDiskName -or $GameDiskId) -and
      (!$GameDiskName -or !$GameDiskId -or $Profile -ne 'Gaming' -or $PrimaryRegion -ne 'Singapore')) {
    throw 'Specify both disk name and numeric ID with the Singapore Gaming profile.'
  }
  $script:retainedSource = if ($GameDiskName) { "projects/$Project/zones/asia-southeast1-c/disks/$GameDiskName" }
  $script:runtimeSeconds = 3600
  $script:gamingArgs = @()
  if ($Profile -eq 'Gaming') {
    if ($GamingMachine -notin 'g2-standard-4', 'g2-standard-8' -or $PrimaryRegion -notin 'Singapore', 'Taiwan' -or
        $SessionMinutes -lt 15 -or $SessionMinutes -gt 480) { throw 'Invalid gaming manifest configuration.' }
    $locations = if ($PrimaryRegion -eq 'Singapore') { @('asia-southeast1-c', 'asia-east1-b') }
      else { @('asia-east1-b', 'asia-southeast1-c') }
    if ($PrimaryOnly -or $GameDiskName) { $locations = @($locations[0]) }
    $script:hardware = @{ Zones = $locations; Machine = $GamingMachine; Gpu = 'nvidia-l4-vws' }
    $script:runtimeSeconds = 60 * $SessionMinutes
    $script:gamingArgs = @('-var=configure_gaming=true', "-var=session_minutes=$SessionMinutes",
      "-var=enable_streaming=$(([bool]$EnableStreaming).ToString().ToLowerInvariant())")
    if ($GameDiskName) { $script:gamingArgs += "-var=game_disk=$GameDiskName" }
  } else { $script:hardware = $profiles[$Profile] }
  if (-not $hardware) { throw 'Unknown fallback hardware profile.' }
  $script:zones = $hardware.Zones
}

Set-FallbackProfile
$root = Join-Path (Get-GamingRuntimeRoot) 'sessions'
$config = @('main.tf', 'providers.tf', 'versions.tf', 'variables.tf', 'outputs.tf', '.terraform.lock.hcl')
$capacityErrors = @('ZONE_RESOURCE_POOL_EXHAUSTED', 'ZONE_RESOURCE_POOL_EXHAUSTED_WITH_DETAILS',
  'REGION_RESOURCE_POOL_EXHAUSTED_WITH_DETAILS', 'POOL_CAPACITY_INSUFFICIENT')

function Invoke-Terraform([string]$Directory, [string[]]$Arguments) {
  $result = & terraform "-chdir=$Directory" @Arguments
  if ($LASTEXITCODE) { throw "terraform $($Arguments[0]) failed ($LASTEXITCODE). $($result -join [Environment]::NewLine)" }
  $result
}

function Get-CloudJson([string[]]$Arguments) {
  $result = & gcloud.cmd @Arguments "--project=$Project" '--format=json'
  if ($LASTEXITCODE) { throw "Google Cloud query failed: $($Arguments -join ' ')" }
  ($result -join [Environment]::NewLine) | ConvertFrom-Json
}

function Assert-RetainedDiskDetached {
  if (!$GameDiskName) { return }
  $disk = Get-CloudJson @('compute', 'disks', 'describe', $GameDiskName, '--zone=asia-southeast1-c')
  Assert-GamingDiskIdentity $disk $Project $GameDiskName $GameDiskId -Detached
}

function Get-AttemptResources($Candidate) {
  $name = $Candidate.name
  $region = $Candidate.zone -replace '-[a-z]$', ''
  $checks = @(
    @{ Query = @('instances'); Name = $name; Address = 'google_compute_instance.gaming'; Id = "projects/$Project/zones/$($Candidate.zone)/instances/$name" }
    @{ Query = @('disks'); Name = $name; Address = $null; Id = $null }
    @{ Query = @('firewall-rules'); Name = "$name-iap-rdp"; Address = 'google_compute_firewall.iap_rdp'; Id = "projects/$Project/global/firewalls/$name-iap-rdp" }
    @{ Query = @('networks', 'subnets'); Name = "$name-subnet"; Address = 'google_compute_subnetwork.gaming'; Id = "projects/$Project/regions/$region/subnetworks/$name-subnet" }
    @{ Query = @('networks'); Name = "$name-vpc"; Address = 'google_compute_network.gaming'; Id = "projects/$Project/global/networks/$name-vpc" }
    @{ Query = @('addresses'); Name = $name; Address = $null; Id = $null }
  )
  foreach ($check in $checks) {
    $items = @(Get-CloudJson (@('compute') + $check.Query + @('list', "--filter=name=$($check.Name)")))
    foreach ($item in $items | Where-Object name -eq $check.Name) {
      if (($item.zone -and $item.zone.Split('/')[-1] -ne $Candidate.zone) -or
          ($item.region -and $item.region.Split('/')[-1] -ne $region)) {
        throw "Unexpected location for $($item.name). Cleanup halted."
      }
      [pscustomobject]@{ Query = $check.Query[-1]; Address = $check.Address; Id = $check.Id; Resource = $item }
    }
  }
}

function Wait-AttemptOperations($Candidate) {
  $name = $Candidate.name
  $deadline = [DateTimeOffset]::UtcNow.AddMinutes(3)
  do {
    $resourceNames = @($name, "$name-iap-rdp", "$name-subnet", "$name-vpc")
    $operations = @(Get-CloudJson @('compute', 'operations', 'list', "--filter=targetLink:$name") |
      Where-Object { $_.targetLink -and $_.targetLink.Split('/')[-1] -in $resourceNames })
    if (-not ($operations | Where-Object status -ne 'DONE')) { return $operations }
    Start-Sleep -Seconds 5
  } while ([DateTimeOffset]::UtcNow -lt $deadline)
  throw "Cloud operations for $name are still pending. No further zones were attempted."
}

function Get-TrackedAddresses([string]$Directory) {
  if (Test-Path -LiteralPath (Join-Path $Directory 'terraform.tfstate')) {
    Invoke-Terraform $Directory @('state', 'list')
  }
}

function Remove-TestResources($Candidate, [string]$Directory) {
  $variables = @("-var=project_id=$Project", "-var=zone=$($Candidate.zone)", "-var=instance_name=$($Candidate.name)",
    '-var=spot=false', '-var=one_hour_limit=true', "-var=machine_type=$($hardware.Machine)", "-var=gpu_type=$($hardware.Gpu)", "-var=iap_member=$IapMember")
  $variables += $gamingArgs
  $tracked = @(Get-TrackedAddresses $Directory)
  if ($GameDiskName -and ($tracked | Where-Object { $_ -notmatch '^(data\.google_compute_image\.windows|google_compute_instance\.gaming|google_compute_network\.gaming|google_compute_subnetwork\.gaming|google_compute_firewall\.iap_rdp|google_iap_tunnel_instance_iam_member\.rdp\[0\])$' })) {
    throw 'Unexpected session-state resource. Teardown stopped before planning destruction.'
  }
  $resources = @(Get-AttemptResources $Candidate)
  if ($GameDiskName) {
    $instance = ($resources | Where-Object Address -eq 'google_compute_instance.gaming').Resource
    if ($instance -and (!$instance.disks -or
        (($instance.disks | Where-Object { !$_.boot }) -and
            !(Test-GamingDiskAttachment $instance.disks $retainedSource -Observed)))) {
      throw 'Could not prove the VM has only the approved non-auto-deleting disk. Cleanup halted.'
    }
  }
  foreach ($item in $resources) {
    if ($item.Address -and $item.Address -notin $tracked) {
      Invoke-Terraform $Directory (@('import', '-input=false', '-no-color') + $variables + @($item.Address, $item.Id)) |
        Write-Host
    }
  }
  Invoke-Terraform $Directory (@('plan', '-destroy', '-input=false', '-no-color', '-out=cleanup.tfplan') + $variables) |
    Select-String '^Plan:' | Write-Host
  if ($GameDiskName) {
    $cleanup = Invoke-Terraform $Directory @('show', '-json', 'cleanup.tfplan') | ConvertFrom-Json
    if ($cleanup.resource_changes | Where-Object {
      $_.mode -eq 'managed' -and ($_.type -eq 'google_compute_disk' -or ($_.change.actions -join ',') -notin 'delete','no-op')
    }) { throw 'Cleanup plan has an unexpected change. No cleanup was applied.' }
  }
  Invoke-Terraform $Directory @('apply', '-input=false', '-no-color', 'cleanup.tfplan') | Write-Host
  $remaining = @(Get-AttemptResources $Candidate)
  $disk = @($remaining | Where-Object Query -eq 'disks')
  if ($disk | Where-Object {
    $_.Resource.name -like 'gcp-cloud-gaming-library-*' -or $_.Resource.labels.purpose -eq 'cloud-gaming-library'
  }) { throw 'A retained disk appeared in the disposable boot-disk cleanup inventory. No disk was deleted.' }
  if ($disk.Count -eq 1 -and $remaining.Count -eq 1 -and -not $disk[0].Resource.users) {
    & gcloud.cmd compute disks delete $Candidate.name "--project=$Project" "--zone=$($Candidate.zone)" --quiet
    if ($LASTEXITCODE) { throw 'Could not delete the detached test boot disk.' }
  }
  if (@(Get-TrackedAddresses $Directory).Count -or @(Get-AttemptResources $Candidate).Count) {
    throw "Cleanup verification failed for $($Candidate.name). No further zones were attempted."
  }
  Assert-RetainedDiskDetached
  if ($GameDiskName) { Get-GamingDiskNotice $GameDiskName $GameDiskId | Write-Warning }
}

function Assert-ReviewablePlan([string]$Directory, $Candidate) {
  $json = Invoke-Terraform $Directory @('show', '-json', 'approved.tfplan') | ConvertFrom-Json
  $changes = @($json.resource_changes | Where-Object mode -eq 'managed')
  $expected = @('google_compute_instance.gaming', 'google_compute_network.gaming',
    'google_compute_subnetwork.gaming', 'google_compute_firewall.iap_rdp', 'google_iap_tunnel_instance_iam_member.rdp[0]')
  $vm = ($changes | Where-Object address -eq 'google_compute_instance.gaming').change.after
  if ($changes.Count -ne $expected.Count -or ($changes | Where-Object {
        $_.address -notin $expected -or ($_.change.actions -join ',') -ne 'create'
      }) -or $vm.name -ne $Candidate.name -or $vm.project -ne $Project -or $vm.zone -ne $Candidate.zone -or
      $vm.machine_type -ne $hardware.Machine -or $vm.scheduling[0].provisioning_model -ne 'STANDARD' -or
      $vm.scheduling[0].max_run_duration[0].seconds -ne $runtimeSeconds -or
      $vm.scheduling[0].instance_termination_action -ne 'DELETE' -or $vm.scheduling[0].automatic_restart -ne $false -or
      !(Test-GamingDiskAttachment $vm.attached_disk $retainedSource) -or
      $vm.guest_accelerator[0].type -ne $hardware.Gpu -or $vm.guest_accelerator[0].count -ne 1) {
    throw "Saved plan does not match the approved Standard GPU fallback in $($Candidate.zone)."
  }
}

function Enter-FallbackLock {
  $timer = [Diagnostics.Stopwatch]::StartNew()
  do {
    try { return [IO.File]::Open((Join-Path $root 'execution.lock'), 'OpenOrCreate', 'ReadWrite', 'None') }
    catch [IO.IOException] {
      if ((!$StopWinner -and !$MonitorWinner) -or $timer.Elapsed.TotalSeconds -ge 180) { throw }
      Start-Sleep -Seconds 3
    }
  } while ($true)
}

$priorToken = $env:GOOGLE_OAUTH_ACCESS_TOKEN
$priorCache = $env:TF_PLUGIN_CACHE_DIR
$lock = $null
try {
  if ($env:TF_DATA_DIR -or (Get-ChildItem Env:TF_CLI_ARGS* -ErrorAction SilentlyContinue)) {
    throw 'Clear TF_DATA_DIR and TF_CLI_ARGS overrides before running the fallback.'
  }
  $token = & gcloud.cmd auth print-access-token
  if ($LASTEXITCODE -or -not $token) { throw 'Google Cloud authentication failed.' }
  $env:GOOGLE_OAUTH_ACCESS_TOKEN = $token
  New-Item -ItemType Directory -Path $root -Force | Out-Null
  $lock = Enter-FallbackLock
  $cache = Join-Path (Get-GamingRuntimeRoot) 'terraform-cache'
  New-Item -ItemType Directory -Path $cache -Force | Out-Null
  $env:TF_PLUGIN_CACHE_DIR = $cache

  if (-not $Apply -and -not $MonitorWinner -and -not $StopWinner) { $RunId = [guid]::NewGuid().ToString('N').Substring(0, 8) }
  $run = Join-Path $root $RunId
  $manifestPath = Join-Path $run 'manifest.json'
  if (-not $Apply -and -not $MonitorWinner -and -not $StopWinner) {
    Assert-RetainedDiskDetached
    New-Item -ItemType Directory -Path $run | Out-Null
    $candidates = for ($index = 0; $index -lt $zones.Count; $index++) {
      $nameId = if ($ReviewedRunId) { $ReviewedRunId } else { $RunId }
      $candidate = [pscustomobject]@{ zone = $zones[$index]; name = "gcp-cloud-gaming-f$nameId-$($index + 1)"; planHash = '' }
      $directory = Join-Path $run $candidate.zone
      New-Item -ItemType Directory -Path $directory | Out-Null
      foreach ($file in $config) { Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) "terraform/$file") -Destination $directory }
      if ($Profile -eq 'Gaming') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'guest') -Destination $directory -Recurse
      }
      Invoke-Terraform $directory @('init', '-input=false', '-no-color', '-lockfile=readonly') | Out-Null
      Invoke-Terraform $directory (@('plan', '-input=false', '-no-color', '-out=approved.tfplan',
        "-var=project_id=$Project", "-var=zone=$($candidate.zone)", "-var=instance_name=$($candidate.name)",
        '-var=spot=false', '-var=one_hour_limit=true', "-var=machine_type=$($hardware.Machine)", "-var=gpu_type=$($hardware.Gpu)", "-var=iap_member=$IapMember") + $gamingArgs) |
        Select-String '^Plan:' | Write-Host
      Assert-ReviewablePlan $directory $candidate
      $candidate.planHash = (Get-FileHash -LiteralPath (Join-Path $directory 'approved.tfplan')).Hash
      $candidate
    }
    $manifestData = @{ project = $Project; iapMember = $IapMember; profile = $Profile; candidates = @($candidates) }
    if ($Profile -eq 'Gaming') {
      $manifestData.machine = $GamingMachine
      $manifestData.primaryRegion = $PrimaryRegion
      $manifestData.sessionMinutes = $SessionMinutes
      $manifestData.streaming = [bool]$EnableStreaming
      $manifestData.primaryOnly = [bool]$PrimaryOnly
      if ($GameDiskName) { $manifestData.gameDisk = @{ name = $GameDiskName; id = $GameDiskId } }
    }
    $manifestData |
      ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifestPath
    $manifestHash = (Get-FileHash -LiteralPath $manifestPath).Hash
    & {
      "Standard $Profile fallback run $RunId"
      "Saved-plan manifest SHA-256: $manifestHash"
      if ($GameDiskName) { Get-GamingDiskNotice $GameDiskName $GameDiskId }
      foreach ($candidate in $candidates) {
        ''
        "=== $($candidate.zone) ==="
        "Saved plan SHA-256: $($candidate.planHash)"
        Invoke-Terraform (Join-Path $run $candidate.zone) @('show', '-no-color', 'approved.tfplan')
      }
    } | Set-Content -LiteralPath $ReviewPath
    if ($Structured) {
      [pscustomobject]@{ RunId = $RunId; ManifestHash = $manifestHash }
    } else {
      "Run ID: $RunId"
      "Manifest SHA-256: $manifestHash"
    }
    return
  }

  if ((Get-FileHash -LiteralPath $manifestPath).Hash -ne $ApprovedManifestHash) {
    throw 'Manifest hash does not match the reviewed batch.'
  }
  $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
  $Project = $manifest.project
  $IapMember = $manifest.iapMember
  if ($manifest.profile) { $Profile = $manifest.profile }
  if ($Profile -eq 'Gaming') {
    $GamingMachine = $manifest.machine
    $PrimaryRegion = $manifest.primaryRegion
    $SessionMinutes = $manifest.sessionMinutes
    $EnableStreaming = [bool]$manifest.streaming
    $PrimaryOnly = [bool]$manifest.primaryOnly
    if ($manifest.gameDisk) {
      $GameDiskName = $manifest.gameDisk.name
      $GameDiskId = $manifest.gameDisk.id
    }
  }
  Set-FallbackProfile
  if (($manifest.candidates.zone -join ',') -ne ($zones -join ',')) { throw 'Unexpected fallback zone order.' }
  foreach ($candidate in $manifest.candidates) {
    $directory = Join-Path $run $candidate.zone
    if ((Get-FileHash -LiteralPath (Join-Path $directory 'approved.tfplan')).Hash -ne $candidate.planHash) {
      throw "Saved plan changed for $($candidate.zone)."
    }
    Assert-ReviewablePlan $directory $candidate
  }

  if ($MonitorWinner -or $StopWinner) {
    $journal = Join-Path $run 'execution.log'
    if ($RecoverUnstarted -and !(Test-Path -LiteralPath $journal)) {
      foreach ($planned in $manifest.candidates) {
        Wait-AttemptOperations $planned | Out-Null
        $candidateState = Join-Path $run $planned.zone
        if (@(Get-TrackedAddresses $candidateState).Count -or @(Get-AttemptResources $planned).Count) {
          throw 'Unexpected resources for an unstarted batch. Local recovery is required.'
        }
      }
      $planned = $manifest.candidates[0]
      "$(Get-Date -Format o) SESSION_CLEAN $($planned.zone) $($planned.name)" | Add-Content -LiteralPath $journal
      'Unstarted batch verified empty and closed.'
      return
    }
    $entry = Get-Content -LiteralPath $journal -Tail 1
    if ($entry -match ' (SESSION_CLEAN|CLEAN) ') { 'Session cleanup was already verified.'; return }
    if ($entry -notmatch ' (?<action>WINNER|START) (?<zone>\S+) (?<name>\S+)(?: (?<start>\S+))?$') {
      throw 'The batch journal does not identify an active attempt.'
    }
    $zone = $Matches.zone
    $name = $Matches.name
    $candidate = $manifest.candidates | Where-Object { $_.zone -eq $zone -and $_.name -eq $name }
    if (-not $candidate) { throw 'The attempt is outside the approved manifest.' }
    $directory = Join-Path $run $zone
    if ($MonitorWinner) {
      if ($Matches.action -ne 'WINNER') { throw 'The batch has no active winner to monitor.' }
      $deadline = [DateTimeOffset]::Parse($Matches.start).AddSeconds($runtimeSeconds)
      "Teardown deadline (UTC): $($deadline.ToUniversalTime().ToString('o'))"
      $lock.Dispose()
      $lock = $null
      $elapsed = [Diagnostics.Stopwatch]::StartNew()
      while ([DateTimeOffset]::UtcNow -lt $deadline -and $elapsed.Elapsed.TotalSeconds -lt $runtimeSeconds) {
        if ((Get-Content -LiteralPath $journal -Tail 1) -match ' SESSION_CLEAN ') { 'Session cleanup was already verified.'; return }
        try {
          $instances = @(Get-CloudJson @('compute', 'instances', 'list', "--filter=name=$name") | Where-Object name -eq $name)
          if (-not $instances -or $instances[0].status -in @('TERMINATED', 'STOPPING', 'SUSPENDED')) { break }
        } catch { Write-Warning 'Could not query VM. Compute Engine still enforces the independent runtime limit.' }
        $seconds = [Math]::Min(20, [Math]::Max(1, [Math]::Ceiling(($deadline - [DateTimeOffset]::UtcNow).TotalSeconds)))
        Start-Sleep -Seconds $seconds
      }
      $lock = Enter-FallbackLock
      if ((Get-Content -LiteralPath $journal -Tail 1) -match ' SESSION_CLEAN ') { 'Session cleanup was already verified.'; return }
    }
    Wait-AttemptOperations $candidate | Out-Null
    $token = & gcloud.cmd auth print-access-token
    if ($LASTEXITCODE -or -not $token) { throw 'Could not refresh Google Cloud authentication for teardown.' }
    $env:GOOGLE_OAUTH_ACCESS_TOKEN = $token
    if (Test-Path -LiteralPath (Join-Path $run 'rdp-tunnel.json')) {
      . (Join-Path $PSScriptRoot 'GamingPC.Rdp.ps1')
      try { Stop-GamingDashboardRdp ([pscustomobject]@{ Directory = $run }) }
      catch { Write-Warning 'The local IAP tunnel could not be stopped.' }
    }
    Remove-TestResources $candidate $directory
    if ((Test-Path -LiteralPath (Join-Path $run 'windows-credential.dpapi')) -or
        (Test-Path -LiteralPath (Join-Path $run 'windows-credential.dpapi.tmp'))) {
      . (Join-Path $PSScriptRoot 'GamingPC.Credentials.ps1')
      Remove-GamingDashboardCredentials $run
    }
    "$(Get-Date -Format o) SESSION_CLEAN $zone $name" | Add-Content -LiteralPath $journal
    "Session cleanup verified for $name in $zone."
    return
  }

  foreach ($previousRun in Get-ChildItem -LiteralPath $root -Directory) {
    $previousLog = Join-Path $previousRun.FullName 'execution.log'
    if (Test-Path -LiteralPath $previousLog) {
      $last = Get-Content -LiteralPath $previousLog -Tail 1
      if ($last -match ' START ') { throw "An earlier attempt has unresolved state: $previousLog" }
      foreach ($stateDirectory in Get-ChildItem -LiteralPath $previousRun.FullName -Directory) {
        if (@(Get-TrackedAddresses $stateDirectory.FullName).Count) {
          throw "An earlier batch still manages resources: $($stateDirectory.FullName)"
        }
      }
    }
  }
  $journal = Join-Path $run 'execution.log'
  if (Test-Path -LiteralPath $journal) { throw 'This batch was already started. Inspect its journal and state before creating another batch.' }
  $active = @(Get-CloudJson @('compute', 'instances', 'list', '--filter=name:gcp-cloud-gaming') |
    Where-Object { $_.name -like 'gcp-cloud-gaming*' })
  if ($active.Count) { throw 'A gaming test instance already exists. Clean it up before starting a new batch.' }
  foreach ($candidate in $manifest.candidates) {
    $directory = Join-Path $run $candidate.zone
    if (@(Get-TrackedAddresses $directory).Count -or @(Get-AttemptResources $candidate).Count) {
      throw "Existing resources for $($candidate.name). Stopped without applying another plan."
    }
    Assert-RetainedDiskDetached
    "$(Get-Date -Format o) START $($candidate.zone) $($candidate.name)" | Add-Content -LiteralPath $journal
    $log = Join-Path $directory 'apply.log'
    & terraform "-chdir=$directory" apply -input=false -no-color approved.tfplan 2>&1 |
      Tee-Object -FilePath $log | Write-Host
    $result = $LASTEXITCODE
    if ($result -eq 0) {
      $vm = $null
      try {
        $vm = Get-CloudJson @('compute', 'instances', 'describe', $candidate.name, "--zone=$($candidate.zone)")
        if ($GameDiskName) {
          $disk = Get-CloudJson @('compute', 'disks', 'describe', $GameDiskName, '--zone=asia-southeast1-c')
          Assert-GamingDiskIdentity $disk $Project $GameDiskName $GameDiskId
          $users = @($disk.users | Where-Object { $_ })
          if ($users.Count -ne 1 -or $users[0] -cnotmatch "/projects/$Project/zones/$($candidate.zone)/instances/$($candidate.name)$") {
            throw 'Could not verify that the winning instance is the exclusive disk writer.'
          }
        }
      } catch {
        $vm = $null
        Write-Warning 'Could not verify the running VM. Reconciling test resources before exit.'
      }
      if ($vm -and $vm.status -eq 'RUNNING' -and $vm.scheduling.provisioningModel -eq 'STANDARD' -and
          $vm.machineType.Split('/')[-1] -eq $hardware.Machine -and
          [long]$vm.scheduling.maxRunDuration.seconds -eq $runtimeSeconds -and $vm.scheduling.instanceTerminationAction -eq 'DELETE' -and
          (!$GameDiskName -or (Test-GamingDiskAttachment $vm.disks $retainedSource -Observed)) -and
          $vm.guestAccelerators.acceleratorType.Split('/')[-1] -eq $hardware.Gpu) {
        $started = if ($vm.lastStartTimestamp) { [DateTimeOffset]$vm.lastStartTimestamp } else { [DateTimeOffset]::UtcNow }
        "$(Get-Date -Format o) WINNER $($candidate.zone) $($candidate.name) $($started.ToString('o'))" |
          Add-Content -LiteralPath $journal
        "VM $($candidate.name) is running in $($candidate.zone). Terraform state: $directory"
        return
      }
    }
    $operations = @(Wait-AttemptOperations $candidate)
    $insert = $operations | Where-Object {
      $_.operationType -eq 'insert' -and $_.targetLink -like "*/instances/$($candidate.name)"
    } | Sort-Object insertTime -Descending | Select-Object -First 1
    $capacityFailed = $result -ne 0 -and $insert -and
      @($insert.error.errors.code | Where-Object { $_ -in $capacityErrors }).Count -gt 0
    Remove-TestResources $candidate $directory
    "$(Get-Date -Format o) CLEAN $($candidate.zone) $($candidate.name)" | Add-Content -LiteralPath $journal
    if (-not $capacityFailed) { throw "Attempt failed for a reason other than confirmed capacity. Cleanup verified. See $log." }
  }
  'All approved zones returned capacity errors. Cleanup verified for every attempt.'
} finally {
  if ($lock) { $lock.Dispose() }
  $env:TF_PLUGIN_CACHE_DIR = $priorCache
  $env:GOOGLE_OAUTH_ACCESS_TOKEN = $priorToken
}
