# Two Talos clusters at different providers, joined by site-to-site WireGuard gateways,
# with Cilium ClusterMesh on top. Nodes reach each other via private addresses.
#
#   Hetzner 10.10.0.0/24  <-- hcloud route --> gw-hz ==== WireGuard ==== gw-do <-- Talos route --> DO 10.20.0.0/20

data "http" "my_ip" {
  count = var.admin_cidrs == null ? 1 : 0
  url   = "https://ipv4.icanhazip.com"
}

locals {
  admin_cidrs = var.admin_cidrs != null ? var.admin_cidrs : ["${chomp(data.http.my_ip[0].response_body)}/32"]
  ssh_key     = trimspace(file(pathexpand(var.ssh_public_key_path)))

  wg_port = 51820

  # pod CIDRs must differ: ClusterMesh routes pods by CIDR; service CIDRs may overlap
  hz = {
    name         = "hz"
    id           = 1
    network_cidr = "10.0.0.0/8" # wide Hetzner network: DHCP gives nodes 10.0.0.0/8 via 10.0.0.1
    node_cidr    = "10.10.0.0/24"
    pod_cidr     = "10.244.0.0/16"
    gw_ip        = "10.10.0.5"
    tunnel_ip    = "192.168.99.1"
    nodes = {
      cp-1 = { role = "controlplane", ip = "10.10.0.11", type = "cx23" }
      w-1  = { role = "worker", ip = "10.10.0.21", type = "cx23" }
      w-2  = { role = "worker", ip = "10.10.0.22", type = "cx23" }
    }
  }

  do = {
    name      = "do"
    id        = 2
    node_cidr = var.do_vpc_cidr
    pod_cidr  = "10.245.0.0/16"
    tunnel_ip = "192.168.99.2"
    nodes = {
      cp-1 = { role = "controlplane", size = "s-2vcpu-4gb" }
      w-1  = { role = "worker", size = "s-2vcpu-2gb" }
      w-2  = { role = "worker", size = "s-2vcpu-2gb" }
    }
  }
}

# --- Talos images from Image Factory, no extensions ---

resource "talos_image_factory_schematic" "this" {
  schematic = yamlencode({ customization = {} })
}

data "talos_image_factory_urls" "hcloud" {
  talos_version = var.talos_version
  schematic_id  = talos_image_factory_schematic.this.id
  platform      = "hcloud"
  architecture  = "amd64"
}

data "talos_image_factory_urls" "do" {
  talos_version = var.talos_version
  schematic_id  = talos_image_factory_schematic.this.id
  platform      = "digital-ocean"
  architecture  = "amd64"
}

# --- WireGuard between gateways ---

resource "wireguard_asymmetric_key" "gw" {
  for_each = toset(["hz", "do"])
}

# Only the DO gateway has an Endpoint: the Hetzner gateway learns the peer address from the handshake.
# This avoids a cycle where each gateway IP is needed in the other's user_data.
# two separate locals: a single map makes Terraform see a cycle through module.net_hz outputs
locals {
  gw_user_data_hz = templatefile("${path.module}/templates/wg-gateway.yaml.tftpl", {
    tunnel_ip       = local.hz.tunnel_ip
    port            = local.wg_port
    private_key     = wireguard_asymmetric_key.gw["hz"].private_key
    peer_public_key = wireguard_asymmetric_key.gw["do"].public_key
    peer_endpoint   = ""
    private_dhcp    = true
    allowed_ips     = ["${local.do.tunnel_ip}/32", local.do.node_cidr]
  })
  gw_user_data_do = templatefile("${path.module}/templates/wg-gateway.yaml.tftpl", {
    tunnel_ip       = local.do.tunnel_ip
    port            = local.wg_port
    private_key     = wireguard_asymmetric_key.gw["do"].private_key
    peer_public_key = wireguard_asymmetric_key.gw["hz"].public_key
    peer_endpoint   = "${module.net_hz.gw_public_ip}:${local.wg_port}"
    private_dhcp    = false
    allowed_ips     = ["${local.hz.tunnel_ip}/32", local.hz.node_cidr]
  })
}

# --- networks, gateways and VMs ---

module "net_hz" {
  source = "./modules/net-hcloud"

  name           = local.hz.name
  location       = var.hcloud_location
  network_cidr   = local.hz.network_cidr
  subnet_cidr    = local.hz.node_cidr
  nodes          = local.hz.nodes
  gw_ip          = local.hz.gw_ip
  gw_user_data   = local.gw_user_data_hz
  remote_cidrs   = [local.do.node_cidr]
  talos_image    = data.talos_image_factory_urls.hcloud.urls.disk_image
  talos_version  = var.talos_version
  admin_cidrs    = local.admin_cidrs
  ssh_public_key = local.ssh_key
  wg_port        = local.wg_port
}

module "net_do" {
  source = "./modules/net-do"

  name           = local.do.name
  region         = var.do_region
  vpc_name       = var.do_vpc_name
  vpc_cidr       = local.do.node_cidr
  nodes          = local.do.nodes
  gw_user_data   = local.gw_user_data_do
  remote_cidrs   = [local.hz.node_cidr]
  talos_image    = data.talos_image_factory_urls.do.urls.disk_image
  admin_cidrs    = local.admin_cidrs
  ssh_public_key = local.ssh_key
  wg_port        = local.wg_port
}

# --- shared Cilium CA: certgen issues ClusterMesh certs from it, no manual cert exchange ---

resource "tls_private_key" "cilium_ca" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "cilium_ca" {
  private_key_pem       = tls_private_key.cilium_ca.private_key_pem
  is_ca_certificate     = true
  validity_period_hours = 24 * 365 * 3
  allowed_uses          = ["cert_signing", "crl_signing", "digital_signature", "key_encipherment"]

  subject {
    common_name  = "Cilium CA"
    organization = "talos-mesh"
  }
}

locals {
  cilium_ca = {
    cert = tls_self_signed_cert.cilium_ca.cert_pem
    key  = tls_private_key.cilium_ca.private_key_pem
  }
}

# --- clusters ---

module "cluster_hz" {
  source = "./modules/talos-cluster"

  name               = local.hz.name
  cluster_id         = local.hz.id
  nodes              = module.net_hz.nodes
  node_cidr          = local.hz.node_cidr
  pod_cidr           = local.hz.pod_cidr
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  installer_image    = data.talos_image_factory_urls.hcloud.urls.installer
  cilium_version     = var.cilium_version
  cilium_mtu         = var.cilium_mtu
  out_dir            = "${path.module}/.out"
  cilium_ca          = local.cilium_ca
  remote_clusters    = [{ name = local.do.name, ips = [for n in module.net_do.nodes : n.private_ip] }]

  # Hetzner: private network on eth1 via DHCP; the route to DO comes from the cloud (hcloud_network_route)
  platform_patches = [yamlencode({
    machine = {
      network = {
        interfaces = [
          { interface = "eth0", dhcp = true },
          { interface = "eth1", dhcp = true },
        ]
      }
    }
  })]
}

module "cluster_do" {
  source = "./modules/talos-cluster"

  name               = local.do.name
  cluster_id         = local.do.id
  nodes              = module.net_do.nodes
  node_cidr          = local.do.node_cidr
  pod_cidr           = local.do.pod_cidr
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  installer_image    = data.talos_image_factory_urls.do.urls.installer
  cilium_version     = var.cilium_version
  cilium_mtu         = var.cilium_mtu
  out_dir            = "${path.module}/.out"
  cilium_ca          = local.cilium_ca
  remote_clusters    = [{ name = local.hz.name, ips = [for n in module.net_hz.nodes : n.private_ip] }]

  # DO: Talos platform sets the eth1 address from metadata; the route to Hetzner via the gateway is here
  platform_patches = [yamlencode({
    machine = {
      network = {
        interfaces = [{
          interface = "eth1"
          routes    = [{ network = local.hz.node_cidr, gateway = module.net_do.gw_private_ip }]
        }]
      }
    }
  })]
}
