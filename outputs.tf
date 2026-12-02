output "nodes" {
  value = {
    hz = module.net_hz.nodes
    do = module.net_do.nodes
  }
}

output "gateways" {
  value = {
    hz = { public = module.net_hz.gw_public_ip, private = module.net_hz.gw_private_ip }
    do = { public = module.net_do.gw_public_ip, private = module.net_do.gw_private_ip }
  }
}

# kubeconfig and talosconfig go to .out/ (gitignored) instead of terraform output
resource "local_sensitive_file" "kubeconfig" {
  for_each = { hz = module.cluster_hz, do = module.cluster_do }

  filename        = "${path.module}/.out/kubeconfig-${each.key}"
  content         = each.value.kubeconfig
  file_permission = "0600"
}

# talosconfig-<name> is written by the talos-cluster module itself: the Cilium sync needs it
