# DO assigns private IPs at Droplet creation, they cannot be set upfront
output "nodes" {
  value = {
    for k, d in digitalocean_droplet.node : k => {
      role       = var.nodes[k].role
      public_ip  = d.ipv4_address
      private_ip = d.ipv4_address_private
    }
  }
  depends_on = [digitalocean_firewall.nodes]
}

output "gw_public_ip" {
  value = digitalocean_droplet.gw.ipv4_address
}

output "gw_private_ip" {
  value = digitalocean_droplet.gw.ipv4_address_private
}
