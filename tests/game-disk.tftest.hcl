mock_provider "google" {}

variables {
  project_id       = "mock-project"
  zone             = "asia-southeast1-c"
  machine_type     = "g2-standard-8"
  gpu_type         = "nvidia-l4-vws"
  configure_gaming = true
  iap_member       = "user:mock@example.test"
  session_minutes  = 60
  enable_streaming = true
}

override_data {
  target = data.google_compute_image.windows
  values = {
    self_link = "https://www.googleapis.com/compute/v1/projects/windows-cloud/global/images/windows-server-2022-fixture"
  }
}

run "disposable_defaults" {
  command = plan

  assert {
    condition     = length(google_compute_instance.gaming.attached_disk) == 0
    error_message = "Disposable profile must not attach retained storage."
  }

  assert {
    condition     = !contains(keys(google_compute_instance.gaming.metadata), "gaming-game-disk")
    error_message = "Disposable profile must not publish a disk identity."
  }
}

run "singapore_retained_disk" {
  command = plan

  variables {
    game_disk = "gcp-cloud-gaming-library-fixture"
  }

  assert {
    condition     = one(google_compute_instance.gaming.attached_disk).source == "projects/mock-project/zones/asia-southeast1-c/disks/gcp-cloud-gaming-library-fixture"
    error_message = "The retained disk must refer to the exact Singapore source."
  }

  assert {
    condition     = one(google_compute_instance.gaming.attached_disk).mode == "READ_WRITE" && !one(google_compute_instance.gaming.attached_disk).force_attach
    error_message = "The VM must attach only as a normal single writer."
  }

  assert {
    condition     = one(one(google_compute_instance.gaming.scheduling).max_run_duration).seconds == 3600 && one(google_compute_instance.gaming.scheduling).instance_termination_action == "DELETE" && one(google_compute_instance.gaming.boot_disk).auto_delete
    error_message = "A retained data disk must not change VM or boot-disk expiry."
  }

  assert {
    condition     = length(google_compute_firewall.iap_rdp.source_ranges) == 1 && contains(google_compute_firewall.iap_rdp.source_ranges, "35.235.240.0/20")
    error_message = "The retained disk must not change IAP-only ingress."
  }
}

run "reject_wrong_zone" {
  command = plan

  variables {
    game_disk = "gcp-cloud-gaming-library-fixture"
    zone      = "asia-east1-b"
  }

  expect_failures = [google_compute_instance.gaming]
}

run "retained_disk_rdp_only" {
  command = plan

  variables {
    game_disk        = "gcp-cloud-gaming-library-fixture"
    enable_streaming = false
  }

  assert {
    condition     = google_compute_instance.gaming.metadata["gaming-streaming"] == "false"
    error_message = "An RDP-only session must skip streaming installation and authentication."
  }

  assert {
    condition = (
      strcontains(google_compute_instance.gaming.metadata["windows-startup-script-ps1"], filebase64("guest/Mount-GamingDisk.ps1")) &&
      !strcontains(google_compute_instance.gaming.metadata["windows-startup-script-ps1"], filebase64("guest/Complete-GamingStreaming.ps1"))
    )
    error_message = "An RDP-only library session must deliver the disk helper without the streaming helper."
  }
}
