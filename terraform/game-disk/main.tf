variable "project_id" {
  type = string
}

variable "name" {
  type = string

  validation {
    condition     = can(regex("^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$", var.name))
    error_message = "Use a gcp-cloud-gaming-library name."
  }
}

provider "google" {
  project = var.project_id
  region  = "asia-southeast1"
  zone    = "asia-southeast1-c"
}

resource "google_compute_disk" "library" {
  project = var.project_id
  zone    = "asia-southeast1-c"
  name    = var.name
  size    = 20
  type    = "pd-balanced"
  labels  = { purpose = "cloud-gaming-library" }
  lifecycle { prevent_destroy = true }
}

output "disk_id" {
  value = google_compute_disk.library.disk_id
}
