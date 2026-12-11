$ErrorActionPreference='Stop'
$source=(Join-Path (Split-Path -Parent $PSScriptRoot) 'powershell/Invoke-StandardT4Fallback.ps1')
$zones=@('asia-southeast1-c','asia-east1-b')
$library='gcp-cloud-gaming-library-fixture'
$diskPath="projects/mock-project/zones/asia-southeast1-c/disks/$library"
function terraform {
  $global:LASTEXITCODE=0
  $dir=$args[0].Substring(7)
  $zone=Split-Path $dir -Leaf
  $candidate=$global:fallbackMock.Candidates | Where-Object zone -eq $zone
  switch ($args[1]) {
    show {
      if ($args[-1] -eq 'cleanup.tfplan') {
        $type = if ($global:fallbackMock.Scenario -eq 'RetainedUnsafePlan') { 'google_compute_disk' } else { 'google_compute_instance' }
        return (@{resource_changes=@(@{mode='managed';type=$type;change=@{actions=@('delete')}})} | ConvertTo-Json -Depth 8)
      }
      $addresses=@('google_compute_instance.gaming','google_compute_network.gaming','google_compute_subnetwork.gaming',
        'google_compute_firewall.iap_rdp','google_iap_tunnel_instance_iam_member.rdp[0]')
      $changes=foreach($address in $addresses) {
        @{mode='managed';address=$address;change=@{actions=@('create');after=@{
          name=$candidate.name;project='mock-project';zone=$zone;machine_type='g2-standard-8';
          scheduling=@(@{provisioning_model='STANDARD';max_run_duration=@(@{seconds=5400});instance_termination_action='DELETE';automatic_restart=$false});
          guest_accelerator=@(@{type='nvidia-l4-vws';count=1});
          attached_disk=if ($global:fallbackMock.Retained) { @(@{source=$diskPath;device_name='cg-game-library';mode='READ_WRITE';force_attach=$false}) } else { @() }
        }}}
      }
      @{resource_changes=@($changes)} | ConvertTo-Json -Depth 12 -Compress
    }
    state {
      if ($global:fallbackMock.Tracked) { 'google_compute_instance.gaming' }
    }
    import {
      $global:fallbackMock.Tracked=$true
      'Mock orphan VM imported'
    }
    plan { 'Plan: 0 to add, 0 to change, 1 to destroy.' }
    apply {
      if ($args[-1] -eq 'cleanup.tfplan') {
        $global:fallbackMock.Cleanups++
        $global:fallbackMock.Tracked=$false
        $global:fallbackMock.Vm=''
        if ($global:fallbackMock.Scenario -eq 'CleanupFailure') { $global:LASTEXITCODE=1 }
      } else {
        $global:fallbackMock.Attempts.Add($zone)
        $global:fallbackMock.Vm=$candidate.name
        Set-Content -LiteralPath (Join-Path $dir 'terraform.tfstate') -Value 'mock only'
        if ($global:fallbackMock.Attempts.Count -eq 1 -and $global:fallbackMock.Scenario -ne 'RetainedSuccess') { $global:LASTEXITCODE=1 }
      }
    }
    default { throw "Unexpected Terraform command: $($args -join ' ')" }
  }
}
function gcloud.cmd {
  $global:LASTEXITCODE=0
  if ($args[0] -eq 'auth') { return 'mock-token' }
  if ($args[-1] -ne '--format=json') { throw "Unexpected cloud command: $($args -join ' ')" }
  $items=@()
  switch ($args[1]) {
    operations {
      $vm=$global:fallbackMock.Vm
      $code=if($global:fallbackMock.Scenario -eq 'NonCapacity'){'QUOTA_EXCEEDED'}else{'ZONE_RESOURCE_POOL_EXHAUSTED'}
      $items=@(@{status='DONE';operationType='insert';targetLink="mock/instances/$vm";error=@{errors=@(@{code=$code})}})
    }
    instances {
      $vm=$global:fallbackMock.Vm
      $disks=@(@{boot=$true;autoDelete=$true})
      if ($global:fallbackMock.Retained) { $disks+=@{boot=$false;source=$diskPath;deviceName='cg-game-library';mode='READ_WRITE';autoDelete=$false} }
      if ($args[2] -eq 'describe') {
        return (@{status='RUNNING';disks=$disks;scheduling=@{provisioningModel='STANDARD';maxRunDuration=@{seconds=5400};instanceTerminationAction='DELETE'};machineType='mock/g2-standard-8';
          guestAccelerators=@(@{acceleratorType='mock/nvidia-l4-vws'});lastStartTimestamp=[DateTimeOffset]::UtcNow.AddHours(-2).ToString('o')} |
          ConvertTo-Json -Compress -Depth 6)
      }
      if ($vm) { $items=@(@{name=$vm;disks=$disks;zone="mock/$($global:fallbackMock.Attempts[-1])"}) }
    }
    networks {}
    disks {
      if ($args[2] -eq 'describe') {
        if ($args[3] -ne $library) { throw 'Unexpected disk queried.' }
        $users = if ($global:fallbackMock.Vm) { "https://www.googleapis.com/compute/v1/projects/mock-project/zones/asia-southeast1-c/instances/$($global:fallbackMock.Vm)" }
          elseif ($global:fallbackMock.Scenario -eq 'RetainedBusy') { 'another-writer' }
        return (@{id='123456';name=$library;sizeGb='20';type='mock/diskTypes/pd-balanced';zone='mock/zones/asia-southeast1-c';
          selfLink="https://www.googleapis.com/compute/v1/$diskPath";labels=@{purpose='cloud-gaming-library'};status='READY';users=@($users | Where-Object { $_ })} |
          ConvertTo-Json -Depth 8)
      }
      if ($args[2] -ne 'list') { throw 'Session attempted a direct disk mutation.' }
    }
    addresses {}
    firewall-rules {}
    default { throw "Unexpected cloud query: $($args -join ' ')" }
  }
  ConvertTo-Json -InputObject $items -Compress -Depth 10
}
foreach ($scenario in 'CapacityThenSuccess','NonCapacity','CleanupFailure','RetainedSuccess','RetainedCapacity','RetainedBusy','RetainedUnsafePlan','RetainedInterrupted') {
  $retained = $scenario -like 'Retained*'
  $scratch=Join-Path ([IO.Path]::GetTempPath()) ('cloud-gaming-fallback-mock-' + [guid]::NewGuid().ToString('N'))
  $env:CLOUD_GAMING_RUNTIME_ROOT = $scratch
  $batch = Join-Path $scratch 'sessions\1234abcd'
  New-Item -ItemType Directory -Path $batch -Force | Out-Null
  $null = New-Item -ItemType Directory -Path "$scratch/powershell"
  Copy-Item -LiteralPath $source,(Join-Path (Split-Path -Parent $source) 'GamingPC.Disk.ps1'),(Join-Path (Split-Path -Parent $source) 'GamingPC.Runtime.ps1'),(Join-Path (Split-Path -Parent $source) 'GamingPC.Credentials.ps1') -Destination "$scratch/powershell"
  $candidateCount = if ($retained) { 1 } else { $zones.Count }
  $candidates=for($i=0;$i -lt $candidateCount;$i++){
    $dir=Join-Path $batch $zones[$i]
    New-Item -ItemType Directory -Path $dir | Out-Null
    $plan=Join-Path $dir 'approved.tfplan'
    Set-Content -LiteralPath $plan -Value 'mock only'
    @{zone=$zones[$i];name="gcp-cloud-gaming-f1234abcd-$($i+1)";planHash=(Get-FileHash -LiteralPath $plan).Hash}
  }
  $manifest=Join-Path $batch 'manifest.json'
  $manifestData = @{profile='Gaming';machine='g2-standard-8';primaryRegion='Singapore';sessionMinutes=90;streaming=$true;project='mock-project';iapMember='user:mock@example.test';candidates=@($candidates)}
  if ($retained) { $manifestData.gameDisk = @{name=$library;id='123456'} }
  $manifestData |
    ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifest
  $global:fallbackMock=@{Scenario=$scenario;Candidates=$candidates;Vm='';Tracked=$false;Retained=$retained;Cleanups=0;
    Attempts=[Collections.Generic.List[string]]::new()}
  if ($scenario -eq 'RetainedInterrupted') {
    $global:fallbackMock.Attempts.Add($zones[0])
    $global:fallbackMock.Vm = ($candidates | Select-Object -First 1).name
    $journal = Join-Path $batch 'execution.log'
    "$(Get-Date -Format o) START $($zones[0]) $(($candidates | Select-Object -First 1).name)" | Set-Content -LiteralPath $journal
    & (Join-Path $scratch 'powershell/Invoke-StandardT4Fallback.ps1') -StopWinner -RunId 1234abcd -ApprovedManifestHash (Get-FileHash -LiteralPath $manifest).Hash
    if ((Get-Content -LiteralPath $journal -Tail 1) -notmatch 'SESSION_CLEAN' -or $global:fallbackMock.Cleanups -ne 1) {
      throw 'Interrupted deployment recovery did not reconcile and detach the disk.'
    }
    "Passed simulated scenario: $scenario"
    continue
  }
  $failure=''
  $runner = Join-Path $scratch 'powershell/Invoke-StandardT4Fallback.ps1'
  try {
    & $runner -Apply -RunId 1234abcd -ApprovedManifestHash ('0' * 64)
    throw 'Expected a manifest hash mismatch.'
  } catch {
    if ($_.Exception.Message -notmatch 'Manifest hash does not match') { throw }
  }
  if ($global:fallbackMock.Attempts.Count) { throw 'Hash mismatch started a deployment.' }
  try {
    & (Join-Path $scratch 'powershell/Invoke-StandardT4Fallback.ps1') -Apply -RunId 1234abcd -ApprovedManifestHash (Get-FileHash -LiteralPath $manifest).Hash
  } catch { $failure=$_.Exception.Message }
  if ($scenario -eq 'RetainedBusy') {
    if ($failure -notmatch 'already has an attachment' -or $global:fallbackMock.Attempts.Count) { throw "Busy disk safety failed: $failure" }
    "Passed simulated scenario: $scenario"
    continue
  }
  if (!(Test-Path -LiteralPath (Join-Path $batch 'execution.log'))) { throw "Deployment failed before journaling: $failure" }
  $log=Get-Content -Raw -LiteralPath (Join-Path $batch 'execution.log')
  switch($scenario){
    CapacityThenSuccess {
      if ($failure -or ($global:fallbackMock.Attempts -join ',') -ne ($zones[0..1] -join ',') -or
          $log -notmatch '(?s)CLEAN asia-southeast1-c.*WINNER asia-east1-b') { throw "$scenario : $failure $log" }
    }
    NonCapacity {
      if ($failure -notmatch 'other than confirmed capacity' -or $global:fallbackMock.Attempts.Count -ne 1 -or
          $log -notmatch 'CLEAN') { throw "$scenario : $failure $log" }
    }
    RetainedSuccess {
      if ($failure -or $global:fallbackMock.Attempts.Count -ne 1 -or $log -notmatch 'WINNER asia-southeast1-c') { throw "Unexpected retained success result: $failure $log" }
    }
    RetainedCapacity {
      if ($failure -or $global:fallbackMock.Attempts.Count -ne 1 -or $global:fallbackMock.Cleanups -ne 1 -or $log -notmatch 'CLEAN asia-southeast1-c') {
        throw "Retained capacity cleanup failed: $failure $log"
      }
    }
    RetainedUnsafePlan {
      if ($failure -notmatch 'unexpected change' -or $global:fallbackMock.Cleanups) { throw "Unsafe cleanup was not rejected: $failure" }
    }
    CleanupFailure {
      if ($failure -notmatch 'terraform apply failed' -or $global:fallbackMock.Attempts.Count -ne 1 -or
          $log -match 'CLEAN') { throw "$scenario : $failure $log" }
    }
  }
  if ($scenario -in 'CapacityThenSuccess','RetainedSuccess') {
    $credentialRecord = Join-Path $batch 'windows-credential.dpapi'
    Set-Content -LiteralPath $credentialRecord 'fixture only'
    & (Join-Path $scratch 'powershell/Invoke-StandardT4Fallback.ps1') -MonitorWinner -RunId 1234abcd -ApprovedManifestHash (Get-FileHash -LiteralPath $manifest).Hash
    if ((Get-Content -LiteralPath (Join-Path $batch 'execution.log') -Tail 1) -notmatch 'SESSION_CLEAN') { throw 'Simulated winner teardown failed.' }
    if (Test-Path -LiteralPath $credentialRecord) { throw 'Independent verified teardown left the credential record.' }
  }
  "Passed simulated scenario: $scenario"
  # Test fixtures are deliberately left in the OS temporary folder for repeatable diagnosis.
}
