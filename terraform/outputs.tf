output "instance_name" {
  value = google_compute_instance.gaming.name
}

output "project_id" {
  value = var.project_id
}

output "zone" {
  value = var.zone
}

output "iap_tunnel_command" {
  value = "gcloud compute start-iap-tunnel ${var.instance_name} 3389 --project=${var.project_id} --zone=${var.zone} --local-host-port=127.0.0.1:13389"
}
