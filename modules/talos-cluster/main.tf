terraform {
  required_providers {
    talos = { source = "siderolabs/talos" }
    helm  = { source = "hashicorp/helm" }
  }
}

locals {
  controlplanes = { for k, n in var.nodes : k => n if n.role == "controlplane" }
  workers       = { for k, n in var.nodes : k => n if n.role == "worker" }
  first_cp      = local.controlplanes[sort(keys(local.controlplanes))[0]]

  # nodes reach the API via the private address, outside via the public one (in certSANs; kubeconfig is rewritten in outputs)
  endpoint_private = "https://${local.first_cp.private_ip}:6443"
  endpoint_public  = "https://${local.first_cp.public_ip}:6443"
  cp_public_ips    = [for n in values(local.controlplanes) : n.public_ip]

  # Talos 1.14 generates config as separate documents (KubeNetworkConfig, KubeletConfig, ...);
  # the same fields in legacy v1alpha1 are rejected as a conflict, so patches are documents too
  doc = { apiVersion = "v1alpha1" }

  common_patch = join("---\n", [
    yamlencode({ machine = { certSANs = local.cp_public_ips } }),
    # node InternalIP from the private network: VXLAN and ClusterMesh use it
    yamlencode(merge(local.doc, { kind = "KubeNodeConfig", nodeIP = { validSubnets = [var.node_cidr] } })),
    yamlencode(merge(local.doc, { kind = "KubeNetworkConfig", podSubnets = [var.pod_cidr], serviceSubnets = [var.service_cidr] })),
  ])

  # control plane only: SAN for external kubectl, no flannel and kube-proxy (Cilium replaces both)
  controlplane_patch = join("---\n", [
    yamlencode(merge(local.doc, { kind = "KubeAPIServerConfig", certExtraSANs = local.cp_public_ips })),
    yamlencode(merge(local.doc, { kind = "KubeProxyConfig", enabled = false })),
    yamlencode(merge(local.doc, { kind = "KubeFlannelCNIConfig", "$patch" = "delete" })),
  ])
}

resource "talos_machine_secrets" "this" {
  talos_version = var.talos_version
}

data "talos_machine_configuration" "this" {
  for_each = toset(["controlplane", "worker"])

  cluster_name       = var.name
  cluster_endpoint   = local.endpoint_private
  machine_type       = each.key
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  docs               = false
  examples           = false

  # Cilium is installed as an inline manifest on the control plane only
  config_patches = concat(
    [local.common_patch],
    var.platform_patches,
    each.key == "controlplane" ? [local.controlplane_patch, local.cilium_patch] : [],
  )
}

data "talos_client_configuration" "this" {
  cluster_name         = var.name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = local.cp_public_ips
  nodes                = [for n in values(var.nodes) : n.public_ip]
}

# after boot Talos waits for config on 50000 (maintenance mode); the provider connects via public IP
resource "talos_machine_configuration_apply" "this" {
  for_each = var.nodes

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this[each.value.role].machine_configuration
  node                        = each.value.public_ip
  endpoint                    = each.value.public_ip
}

resource "talos_machine_bootstrap" "this" {
  depends_on = [talos_machine_configuration_apply.this]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.first_cp.public_ip
  endpoint             = local.first_cp.public_ip
}

resource "talos_cluster_kubeconfig" "this" {
  depends_on = [talos_machine_bootstrap.this]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.first_cp.public_ip
  endpoint             = local.first_cp.public_ip
}
