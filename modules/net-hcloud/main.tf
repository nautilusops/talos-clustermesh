terraform {
  required_providers {
    hcloud = { source = "hetznercloud/hcloud" }
    imager = { source = "hcloud-talos/imager" }
  }
}

resource "hcloud_network" "this" {
  name     = var.name
  ip_range = var.network_cidr
}

resource "hcloud_network_subnet" "nodes" {
  network_id   = hcloud_network.this.id
  type         = "cloud"
  network_zone = "eu-central"
  ip_range     = var.subnet_cidr
}

# remote site goes via the gateway; the route lives in the Hetzner cloud router, nothing on the nodes
resource "hcloud_network_route" "remote" {
  for_each = toset(var.remote_cidrs)

  network_id  = hcloud_network.this.id
  destination = each.value
  gateway     = var.gw_ip

  depends_on = [hcloud_server.gw]
}

# snapshot from Image Factory: temp server in rescue, write image, snapshot, cleanup (~5 min)
resource "imager_image" "talos" {
  image_url    = var.talos_image
  architecture = "x86"
  location     = var.location
  labels       = { version = var.talos_version }
}

resource "hcloud_ssh_key" "this" {
  name       = "${var.name}-admin"
  public_key = var.ssh_public_key
}

# --- firewall: Hetzner does not filter the private network, rules cover public addresses only ---

resource "hcloud_firewall" "nodes" {
  name = "${var.name}-nodes"

  rule {
    description = "Talos API"
    direction   = "in"
    protocol    = "tcp"
    port        = "50000"
    source_ips  = var.admin_cidrs
  }
  rule {
    description = "Kubernetes API"
    direction   = "in"
    protocol    = "tcp"
    port        = "6443"
    source_ips  = var.admin_cidrs
  }
  rule {
    direction  = "in"
    protocol   = "icmp"
    source_ips = ["0.0.0.0/0"]
  }
}

resource "hcloud_firewall" "gw" {
  name = "${var.name}-gw"

  rule {
    description = "WireGuard: silent without a peer key, so open to all"
    direction   = "in"
    protocol    = "udp"
    port        = tostring(var.wg_port)
    source_ips  = ["0.0.0.0/0"]
  }
  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = var.admin_cidrs
  }
  rule {
    direction  = "in"
    protocol   = "icmp"
    source_ips = ["0.0.0.0/0"]
  }
}

# --- VMs ---

resource "hcloud_server" "gw" {
  name         = "${var.name}-gw"
  server_type  = var.gw_type
  image        = "ubuntu-24.04"
  location     = var.location
  ssh_keys     = [hcloud_ssh_key.this.id]
  firewall_ids = [hcloud_firewall.gw.id]
  user_data    = var.gw_user_data
  labels       = { cluster = var.name, role = "gateway" }

  public_net {
    ipv4_enabled = true
    ipv6_enabled = false
  }

  network {
    network_id = hcloud_network.this.id
    ip         = var.gw_ip
  }

  depends_on = [hcloud_network_subnet.nodes]
}

resource "hcloud_server" "node" {
  for_each = var.nodes

  name         = "${var.name}-${each.key}"
  server_type  = each.value.type
  image        = imager_image.talos.image_id
  location     = var.location
  ssh_keys     = [hcloud_ssh_key.this.id] # without a key Hetzner emails a root password; Talos has no SSH
  firewall_ids = [hcloud_firewall.nodes.id]
  labels       = { cluster = var.name, role = each.value.role }

  public_net {
    ipv4_enabled = true
    ipv6_enabled = false
  }

  network {
    network_id = hcloud_network.this.id
    ip         = each.value.ip
  }

  depends_on = [hcloud_network_subnet.nodes]
}
