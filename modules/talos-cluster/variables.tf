variable "name" {
  type = string
}

variable "cluster_id" {
  description = "Cluster id for Cilium, unique within the mesh (1-255)"
  type        = number
}

variable "nodes" {
  description = "Output of a net-* module: name => { role, public_ip, private_ip }"
  type = map(object({
    role       = string
    public_ip  = string
    private_ip = string
  }))
}

variable "node_cidr" {
  type = string
}

variable "pod_cidr" {
  description = "Must differ between all clusters in the mesh"
  type        = string
}

variable "service_cidr" {
  type    = string
  default = "10.96.0.0/12"
}

variable "talos_version" {
  type = string
}

variable "kubernetes_version" {
  type = string
}

variable "installer_image" {
  description = "Image Factory installer (for talosctl upgrade)"
  type        = string
}

variable "platform_patches" {
  description = "Provider-specific machine config patches (interfaces, routes)"
  type        = list(string)
  default     = []
}

variable "cilium_version" {
  type = string
}

variable "cilium_mtu" {
  type = number
}

variable "cilium_ca" {
  description = "CA shared by all clusters in the mesh (PEM)"
  type = object({
    cert = string
    key  = string
  })
  sensitive = true
}

variable "clustermesh_port" {
  type    = number
  default = 32379
}

variable "remote_clusters" {
  description = "Mesh peers: name and private node IPs (clustermesh-apiserver NodePort)"
  type = list(object({
    name = string
    ips  = list(string)
  }))
}

variable "out_dir" {
  description = "Where talosconfig-<name> is written (used by the Cilium sync and by the admin)"
  type        = string
}
