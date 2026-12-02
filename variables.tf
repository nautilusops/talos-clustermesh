variable "talos_version" { # https://github.com/siderolabs/talos/releases
  type    = string
  default = "v1.14.7"
}

variable "kubernetes_version" { # Cilium 1.20 is e2e-tested up to 1.36, hence not 1.37
  type    = string
  default = "v1.36.7"
}

variable "cilium_version" { # https://github.com/cilium/cilium/releases
  type    = string
  default = "1.20.5"
}

variable "admin_cidrs" {
  description = "Sources allowed to Talos API (50000), Kubernetes API (6443) and gateway SSH. Defaults to the current public IP."
  type        = list(string)
  default     = null
}

variable "ssh_public_key_path" {
  description = "Key for gateways and Droplets (DO requires a key for custom images; Talos has no SSH)"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "hcloud_location" {
  type    = string
  default = "fsn1"
}

variable "do_region" {
  type    = string
  default = "fra1"
}

# The VPC is created outside the stack (see modules/net-do). DO forbids overlapping
# VPC ranges across regions, so another region needs its own name and range.
variable "do_vpc_name" {
  type    = string
  default = "do-vpc"
}

variable "do_vpc_cidr" {
  type    = string
  default = "10.20.0.0/20"
}

variable "cilium_mtu" {
  # Device MTU = wg0 MTU. Cilium subtracts the VXLAN overhead (50) itself, pods get 1370.
  # Auto-detection would take the NIC MTU (1450/1500) and overflow the tunnel.
  description = "MTU of the WireGuard tunnel between sites"
  type        = number
  default     = 1420
}
