terraform {
  required_providers {
    digitalocean = { source = "digitalocean/digitalocean" }
  }
}

# The first VPC in a region becomes the region default and DO refuses to delete it (403),
# so the VPC lives outside this stack: created once, looked up by name, free of charge.
#   doctl vpcs create --name do-vpc --region fra1 --ip-range 10.20.0.0/20
data "digitalocean_vpc" "this" {
  name = var.vpc_name

  lifecycle {
    postcondition {
      condition     = self.ip_range == var.vpc_cidr && self.region == var.region
      error_message = "VPC ${var.vpc_name} must be ${var.vpc_cidr} in ${var.region}."
    }
  }
}

# DO pulls the image from the Image Factory URL (*.raw.gz) itself, no Spaces needed
resource "digitalocean_custom_image" "talos" {
  name    = "talos-${var.name}"
  url     = var.talos_image
  regions = [var.region]
  # API stores "Unknown OS"; the provider default "Unknown" would show a diff on every plan
  distribution = "Unknown OS"
}

resource "digitalocean_ssh_key" "this" {
  name       = "${var.name}-admin"
  public_key = var.ssh_public_key
}

# a tag-based firewall can only be created once the tag exists (otherwise 422 "tag does not exist")
resource "digitalocean_tag" "this" {
  for_each = toset(concat(["${var.name}-gw", "${var.name}-node"], [for n in values(var.nodes) : "${var.name}-${n.role}"]))
  name     = each.value
}

resource "digitalocean_droplet" "gw" {
  name      = "${var.name}-gw"
  region    = var.region
  size      = var.gw_size
  image     = "ubuntu-24-04-x64"
  vpc_uuid  = data.digitalocean_vpc.this.id
  ssh_keys  = [digitalocean_ssh_key.this.id]
  user_data = var.gw_user_data
  tags      = [digitalocean_tag.this["${var.name}-gw"].id]
}

resource "digitalocean_droplet" "node" {
  for_each = var.nodes

  name     = "${var.name}-${each.key}"
  region   = var.region
  size     = each.value.size
  image    = digitalocean_custom_image.talos.image_id
  vpc_uuid = data.digitalocean_vpc.this.id
  ssh_keys = [digitalocean_ssh_key.this.id] # DO refuses custom-image Droplets without a key
  tags     = [digitalocean_tag.this["${var.name}-node"].id, digitalocean_tag.this["${var.name}-${each.value.role}"].id]
}

# --- firewall: in DO it also filters VPC traffic, so private ranges are allowed explicitly ---

locals {
  private_sources = concat([var.vpc_cidr], var.remote_cidrs)
}

resource "digitalocean_firewall" "nodes" {
  name = "${var.name}-nodes"
  tags = [digitalocean_tag.this["${var.name}-node"].id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "50000"
    source_addresses = var.admin_cidrs
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "6443"
    source_addresses = var.admin_cidrs
  }
  dynamic "inbound_rule" {
    for_each = ["tcp", "udp"]
    content {
      protocol         = inbound_rule.value
      port_range       = "1-65535"
      source_addresses = local.private_sources
    }
  }
  inbound_rule {
    protocol         = "icmp"
    source_addresses = ["0.0.0.0/0"]
  }

  dynamic "outbound_rule" {
    for_each = ["tcp", "udp"]
    content {
      protocol              = outbound_rule.value
      port_range            = "1-65535"
      destination_addresses = ["0.0.0.0/0"]
    }
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0"]
  }
}

resource "digitalocean_firewall" "gw" {
  name = "${var.name}-gw"
  tags = [digitalocean_tag.this["${var.name}-gw"].id]

  inbound_rule {
    protocol         = "udp"
    port_range       = tostring(var.wg_port)
    source_addresses = ["0.0.0.0/0"]
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = var.admin_cidrs
  }
  dynamic "inbound_rule" {
    for_each = ["tcp", "udp"]
    content {
      protocol         = inbound_rule.value
      port_range       = "1-65535"
      source_addresses = local.private_sources
    }
  }
  inbound_rule {
    protocol         = "icmp"
    source_addresses = ["0.0.0.0/0"]
  }

  dynamic "outbound_rule" {
    for_each = ["tcp", "udp"]
    content {
      protocol              = outbound_rule.value
      port_range            = "1-65535"
      destination_addresses = ["0.0.0.0/0"]
    }
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0"]
  }
}
