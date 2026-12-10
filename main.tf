locals {
  region  = regex("^(.*)-[a-z]$", var.zone)[0]
  rdp_tag = "iap-rdp"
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
  machine_type = "n1-standard-4"
  tags         = [local.rdp_tag]

  boot_disk {
    auto_delete = true

    initialize_params {
      image = data.google_compute_image.windows.self_link
      size  = 100
      type  = "pd-balanced"
    }
  }

  guest_accelerator {
    type  = var.gpu_type
    count = 1
  }

  scheduling {
    provisioning_model  = "STANDARD"
    on_host_maintenance = "TERMINATE"
    automatic_restart   = true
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
