locals {
  guest_dir       = fileexists("${path.module}/guest/Initialize-GamingPC.ps1") ? "${path.module}/guest" : "${path.module}/../powershell/guest"
  region          = regex("^(.*)-[a-z]$", var.zone)[0]
  rdp_tag         = "iap-rdp"
  runtime_seconds = var.session_minutes != null ? var.session_minutes * 60 : (var.one_hour_limit ? 3600 : null)
}

data "google_compute_image" "windows" {
  project = "windows-cloud"
  family  = "windows-2022"
}

resource "google_compute_network" "gaming" {
  name                    = "${var.instance_name}-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "gaming" {
  name          = "${var.instance_name}-subnet"
  ip_cidr_range = "10.42.0.0/24"
  network       = google_compute_network.gaming.id
}

resource "google_compute_firewall" "iap_rdp" {
  name          = "${var.instance_name}-iap-rdp"
  network       = google_compute_network.gaming.id
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = [local.rdp_tag]

  allow {
    protocol = "tcp"
    ports    = ["3389"]
  }
}

resource "google_compute_instance" "gaming" {
  name         = var.instance_name
  machine_type = var.machine_type
  tags         = [local.rdp_tag]

  metadata = var.configure_gaming ? merge({
    enable-guest-attributes = "TRUE"
    serial-port-enable      = "FALSE"
    gaming-streaming        = tostring(var.enable_streaming)
    windows-startup-script-ps1 = replace(
      replace(
        file("${local.guest_dir}/Initialize-GamingPC.ps1"),
        "__CLOUD_GAMING_DISK_HELPER__",
        var.game_disk == null ? "" : filebase64("${local.guest_dir}/Mount-GamingDisk.ps1")
      ),
      "__CLOUD_GAMING_STREAM_HELPER__",
      var.enable_streaming ? filebase64("${local.guest_dir}/Complete-GamingStreaming.ps1") : ""
    )
  }, var.game_disk == null ? {} : { gaming-game-disk = var.game_disk }) : null

  boot_disk {
    auto_delete = true

    initialize_params {
      image = data.google_compute_image.windows.self_link
      size  = 100
      type  = "pd-balanced"
    }
  }

  lifecycle {
    precondition {
      condition     = var.game_disk == null || (var.configure_gaming && var.zone == "asia-southeast1-c" && !var.spot && local.runtime_seconds != null)
      error_message = "The retained game disk is only available for time-limited Standard Gaming sessions in Singapore zone c."
    }

    # Password resets append transient public-key requests via gcloud outside Terraform.
    ignore_changes = [metadata["windows-keys"]]

    precondition {
      condition     = !var.configure_gaming || (startswith(var.machine_type, "g2-") && !var.spot && local.runtime_seconds != null && var.iap_member != null)
      error_message = "Gaming automation requires a Standard G2 VM, a runtime limit and an IAP user."
    }
    precondition {
      condition     = (startswith(var.machine_type, "g2-")) == (var.gpu_type == "nvidia-l4-vws")
      error_message = "Use nvidia-l4-vws with a G2 machine, or a T4 accelerator with n1-standard-4."
    }
  }

  dynamic "attached_disk" {
    for_each = var.game_disk == null ? [] : [var.game_disk]
    content {
      source       = "projects/${var.project_id}/zones/${var.zone}/disks/${attached_disk.value}"
      device_name  = "cg-game-library"
      mode         = "READ_WRITE"
      force_attach = false
    }
  }

  guest_accelerator {
    type  = var.gpu_type
    count = 1
  }

  scheduling {
    provisioning_model          = var.spot ? "SPOT" : "STANDARD"
    preemptible                 = var.spot
    on_host_maintenance         = "TERMINATE"
    automatic_restart           = !var.spot && local.runtime_seconds == null
    instance_termination_action = local.runtime_seconds != null ? "DELETE" : (var.spot ? "STOP" : null)

    dynamic "max_run_duration" {
      for_each = local.runtime_seconds != null ? [local.runtime_seconds] : []
      content {
        seconds = max_run_duration.value
      }
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.gaming.id

    # Ephemeral external IPv4 enables outbound downloads through the default route.
    # Inbound RDP is restricted by the dedicated VPC firewall.
    access_config {}
  }
}

resource "google_iap_tunnel_instance_iam_member" "rdp" {
  count    = var.iap_member == null ? 0 : 1
  project  = var.project_id
  zone     = var.zone
  instance = google_compute_instance.gaming.name
  role     = "roles/iap.tunnelResourceAccessor"
  member   = var.iap_member

  condition {
    title      = "rdp-only"
    expression = "destination.port == 3389"
  }
}
