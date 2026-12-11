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
  description = "NVIDIA accelerator SKU. Select a vWS SKU to enable the graphics license."
  type        = string
  default     = "nvidia-tesla-t4-vws"

  validation {
    condition     = contains(["nvidia-tesla-t4-vws", "nvidia-tesla-t4", "nvidia-l4-vws"], var.gpu_type)
    error_message = "Select nvidia-tesla-t4-vws, nvidia-tesla-t4, or nvidia-l4-vws."
  }
}

variable "iap_member" {
  description = "Optional IAM principal for this VM's IAP RDP tunnel, e.g. user:you@example.com."
  type        = string
  default     = null
}

variable "spot" {
  description = "Use interruptible Spot capacity. A preempted VM stops and retains its boot disk until teardown."
  type        = bool
  default     = false
}

variable "one_hour_limit" {
  description = "Ask Compute Engine to delete the VM after one running hour."
  type        = bool
  default     = false
}

variable "machine_type" {
  description = "Compute Engine VM type for the selected accelerator."
  type        = string
  default     = "n1-standard-4"

  validation {
    condition     = contains(["n1-standard-4", "g2-standard-4", "g2-standard-8"], var.machine_type)
    error_message = "Select n1-standard-4, g2-standard-4, or g2-standard-8."
  }
}

variable "session_minutes" {
  description = "Optional independent Compute Engine VM lifetime in minutes."
  type        = number
  default     = null

  validation {
    condition     = var.session_minutes == null ? true : (var.session_minutes >= 15 && var.session_minutes <= 480 && floor(var.session_minutes) == var.session_minutes)
    error_message = "Use a whole session duration between 15 and 480 minutes."
  }
}

variable "configure_gaming" {
  description = "Run the disposable gaming workstation bootstrap and publish non-secret guest readiness."
  type        = bool
  default     = false
}

variable "enable_streaming" {
  description = "Install Sunshine and Tailscale during the gaming workstation bootstrap."
  type        = bool
  default     = false
}

variable "game_disk" {
  description = "Existing opted-in game disk name. The disk is owned by the separate game-disk root."
  type        = string
  default     = null

  validation {
    condition     = var.game_disk == null ? true : can(regex("^gcp-cloud-gaming-library-[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$", var.game_disk))
    error_message = "Use the provisioned gcp-cloud-gaming-library disk name."
  }
}
