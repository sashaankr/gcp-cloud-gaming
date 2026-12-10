variable "project_id" {
  description = "Existing, billing-enabled Google Cloud project ID."
  type        = string
}

variable "zone" {
  description = "Zone with the selected T4 accelerator and sufficient quota."
  type        = string
  default     = "asia-south1-a"

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+-[a-z]$", var.zone))
    error_message = "Use a Compute Engine zone such as asia-south1-a."
  }
}

variable "instance_name" {
  description = "Name for the VM and prefix for the network resources."
  type        = string
  default     = "gcp-cloud-gaming"

  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,48}[a-z0-9])?$", var.instance_name))
    error_message = "Use 1 to 50 lowercase letters, digits or hyphens, starting with a letter and ending with a letter or digit."
  }
}

variable "gpu_type" {
  description = "NVIDIA T4 accelerator SKU. The vWS SKU includes the graphics driver license."
  type        = string
  default     = "nvidia-tesla-t4-vws"

  validation {
    condition     = contains(["nvidia-tesla-t4-vws", "nvidia-tesla-t4"], var.gpu_type)
    error_message = "Select nvidia-tesla-t4-vws or nvidia-tesla-t4."
  }
}

variable "iap_member" {
  description = "Optional IAM principal for this VM's IAP RDP tunnel, e.g. user:you@example.com."
  type        = string
  default     = null
}
