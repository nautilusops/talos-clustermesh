variable "name" {
  type = string
}

variable "region" {
  type = string
}

variable "vpc_name" {
  description = "Existing VPC (kept outside the stack, see main.tf)"
  type        = string
}

variable "vpc_cidr" {
  description = "Expected ip_range of that VPC; Talos routes and the Hetzner side rely on it"
  type        = string
}

variable "nodes" {
  type = map(object({
    role = string
    size = string
  }))
}

variable "gw_size" {
  type    = string
  default = "s-1vcpu-512mb-10gb"
}

variable "gw_user_data" {
  type      = string
  sensitive = true
}

variable "remote_cidrs" {
  type = list(string)
}

variable "talos_image" {
  description = "Image Factory disk image URL (*.raw.gz)"
  type        = string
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
