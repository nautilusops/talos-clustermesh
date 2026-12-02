variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "network_cidr" {
  description = "Whole Hetzner network; must include remote subnets too, otherwise DHCP gives nodes no route to them"
  type        = string
}

variable "subnet_cidr" {
  type = string
}

variable "nodes" {
  type = map(object({
    role = string
    ip   = string
    type = string
  }))
}

variable "gw_ip" {
  type = string
}

variable "gw_type" {
  type    = string
  default = "cx23"
}

variable "gw_user_data" {
  type      = string
  sensitive = true
}

variable "remote_cidrs" {
  type = list(string)
}

variable "talos_image" {
  description = "Image Factory disk image URL (*.raw.xz)"
  type        = string
}

variable "talos_version" {
  type = string
}

variable "admin_cidrs" {
  type = list(string)
}

variable "ssh_public_key" {
  type = string
}

variable "wg_port" {
  type = number
}
