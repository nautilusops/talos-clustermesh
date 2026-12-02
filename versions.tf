terraform {
  required_version = ">= 1.16.0"

  # local state: a sandbox for a couple of days; it holds Talos secrets and WireGuard keys (*.tfstate is gitignored)

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "1.70.2"
    }
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "2.109.0"
    }
    imager = {
      source  = "hcloud-talos/imager" # Talos snapshot in Hetzner from Image Factory
      version = "1.0.26"
    }
    talos = {
      source  = "siderolabs/talos"
      version = "0.12.0"
    }
    helm = {
      source  = "hashicorp/helm" # only data helm_template, never connects to a cluster
      version = "3.3.0"
    }
    wireguard = {
      source  = "OJFord/wireguard"
      version = "0.4.1"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "4.4.2"
    }
    http = {
      source  = "hashicorp/http"
      version = "3.6.3"
    }
    local = {
      source  = "hashicorp/local"
      version = "2.9.1"
    }
  }
}

# tokens come from env: HCLOUD_TOKEN and DIGITALOCEAN_TOKEN
provider "hcloud" {}
provider "digitalocean" {}
provider "imager" {}
provider "talos" {}
provider "helm" {}
