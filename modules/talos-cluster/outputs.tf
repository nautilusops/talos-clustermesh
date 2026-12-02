output "kubeconfig" {
  value     = replace(talos_cluster_kubeconfig.this.kubeconfig_raw, local.endpoint_private, local.endpoint_public)
  sensitive = true
}

output "talosconfig" {
  value     = data.talos_client_configuration.this.talos_config
  sensitive = true
}

# cloud image is already installed on disk, so UnattendedInstallConfig is left alone;
# the installer is only needed for upgrades: talosctl upgrade --image <this>
output "installer_image" {
  value = var.installer_image
}
