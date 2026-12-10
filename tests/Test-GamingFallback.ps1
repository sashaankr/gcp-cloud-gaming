$ErrorActionPreference='Stop'
$source=(Join-Path (Split-Path -Parent $PSScriptRoot) 'Invoke-StandardT4Fallback.ps1')
$zones=@('asia-southeast1-c','asia-east1-b')
function terraform {
  $global:LASTEXITCODE=0
  $dir=$args[0].Substring(7)
  $zone=Split-Path $dir -Leaf
  $candidate=$global:fallbackMock.Candidates | Where-Object zone -eq $zone
  switch ($args[1]) {
    show {
      $addresses=@('google_compute_instance.gaming','google_compute_network.gaming','google_compute_subnetwork.gaming',
        'google_compute_firewall.iap_rdp','google_iap_tunnel_instance_iam_member.rdp[0]')
      $changes=foreach($address in $addresses) {
        @{mode='managed';address=$address;change=@{actions=@('create');after=@{
          name=$candidate.name;project='mock-project';zone=$zone;machine_type='g2-standard-8';
          scheduling=@(@{provisioning_model='STANDARD';max_run_duration=@(@{seconds=5400});instance_termination_action='DELETE';automatic_restart=$false});
          guest_accelerator=@(@{type='nvidia-l4-vws';count=1})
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
        $global:fallbackMock.Tracked=$false
        $global:fallbackMock.Vm=''
        if ($global:fallbackMock.Scenario -eq 'CleanupFailure') { $global:LASTEXITCODE=1 }
      } else {
        $global:fallbackMock.Attempts.Add($zone)
        $global:fallbackMock.Vm=$candidate.name
        Set-Content -LiteralPath (Join-Path $dir 'terraform.tfstate') -Value 'mock only'
        if ($global:fallbackMock.Attempts.Count -eq 1) { $global:LASTEXITCODE=1 }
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
      if ($args[2] -eq 'describe') {
        return (@{status='RUNNING';scheduling=@{provisioningModel='STANDARD';maxRunDuration=@{seconds=5400};instanceTerminationAction='DELETE'};machineType='mock/g2-standard-8';
          guestAccelerators=@(@{acceleratorType='mock/nvidia-l4-vws'});lastStartTimestamp=[DateTimeOffset]::UtcNow.AddHours(-2).ToString('o')} |
          ConvertTo-Json -Compress -Depth 6)
      }
      if ($vm) { $items=@(@{name=$vm;zone="mock/$($global:fallbackMock.Attempts[-1])"}) }
    }
    networks {}
    disks {}
    addresses {}
    firewall-rules {}
    default { throw "Unexpected cloud query: $($args -join ' ')" }
  }
  ConvertTo-Json -InputObject $items -Compress -Depth 10
}
foreach ($scenario in 'CapacityThenSuccess','NonCapacity','CleanupFailure') {
  $scratch=Join-Path ([IO.Path]::GetTempPath()) ('cloud-gaming-fallback-mock-' + [guid]::NewGuid().ToString('N'))
  $batch = Join-Path $scratch '.terraform-fallback\1234abcd'
  New-Item -ItemType Directory -Path $batch -Force | Out-Null
  Copy-Item -LiteralPath $source -Destination $scratch
  $candidates=for($i=0;$i -lt $zones.Count;$i++){
    $dir=Join-Path $batch $zones[$i]
    New-Item -ItemType Directory -Path $dir | Out-Null
    $plan=Join-Path $dir 'approved.tfplan'
    Set-Content -LiteralPath $plan -Value 'mock only'
    @{zone=$zones[$i];name="gcp-cloud-gaming-f1234abcd-$($i+1)";planHash=(Get-FileHash -LiteralPath $plan).Hash}
  }
  $manifest=Join-Path $batch 'manifest.json'
  @{profile='Gaming';machine='g2-standard-8';primaryRegion='Singapore';sessionMinutes=90;streaming=$true;project='mock-project';iapMember='user:mock@example.test';candidates=@($candidates)} |
    ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifest
  $global:fallbackMock=@{Scenario=$scenario;Candidates=$candidates;Vm='';Tracked=$false;
    Attempts=[Collections.Generic.List[string]]::new()}
  $failure=''
  $runner = Join-Path $scratch 'Invoke-StandardT4Fallback.ps1'
  try {
    & $runner -Apply -RunId 1234abcd -ApprovedManifestHash ('0' * 64)
    throw 'Expected a manifest hash mismatch.'
  } catch {
    if ($_.Exception.Message -notmatch 'Manifest hash does not match') { throw }
  }
  if ($global:fallbackMock.Attempts.Count) { throw 'Hash mismatch started a deployment.' }
  try {
    & (Join-Path $scratch 'Invoke-StandardT4Fallback.ps1') -Apply -RunId 1234abcd -ApprovedManifestHash (Get-FileHash -LiteralPath $manifest).Hash
  } catch { $failure=$_.Exception.Message }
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
    CleanupFailure {
      if ($failure -notmatch 'terraform apply failed' -or $global:fallbackMock.Attempts.Count -ne 1 -or
          $log -match 'CLEAN') { throw "$scenario : $failure $log" }
    }
  }
  if ($scenario -eq 'CapacityThenSuccess') {
    & (Join-Path $scratch 'Invoke-StandardT4Fallback.ps1') -MonitorWinner -RunId 1234abcd -ApprovedManifestHash (Get-FileHash -LiteralPath $manifest).Hash
    if ((Get-Content -LiteralPath (Join-Path $batch 'execution.log') -Tail 1) -notmatch 'SESSION_CLEAN') { throw 'Simulated winner teardown failed.' }
  }
  "Passed simulated scenario: $scenario"
  # Test fixtures are deliberately left in the OS temporary folder for repeatable diagnosis.
}
