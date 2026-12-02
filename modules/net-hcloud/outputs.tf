# same shape as net-do: talos-cluster does not care which provider it is
output "nodes" {
  value = {
    for k, s in hcloud_server.node : k => {
      role       = var.nodes[k].role
      public_ip  = s.ipv4_address
      private_ip = var.nodes[k].ip
    }
  }
  depends_on = [hcloud_network_route.remote]
}

output "gw_public_ip" {
  value = hcloud_server.gw.ipv4_address
}

output "gw_private_ip" {
  value = var.gw_ip
}
