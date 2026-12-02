# Talos applies an inline manifest only to objects that do not exist yet (bootstrap),
# so a Cilium version or values change would stop at the machine config.
# `talosctl upgrade-k8s --to <current version>` re-syncs the bootstrap manifests with
# server-side apply and waits for rollouts; Kubernetes itself stays as is.
# The render is deterministic (shared CA, certgen in cluster), so no whitelist is needed.
#
# Requires talosctl of the same minor version as Talos on the PATH.

resource "local_sensitive_file" "talosconfig" {
  filename        = "${var.out_dir}/talosconfig-${var.name}"
  content         = data.talos_client_configuration.this.talos_config
  file_permission = "0600"
}

resource "terraform_data" "cilium_sync" {
  triggers_replace = sha256(data.helm_template.cilium.manifest)

  depends_on = [talos_machine_configuration_apply.this, talos_cluster_kubeconfig.this]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    environment = {
      TALOSCONFIG = abspath(local_sensitive_file.talosconfig.filename)
      CP          = local.first_cp.public_ip
      ENDPOINT    = local.endpoint_public
      K8S         = trimprefix(var.kubernetes_version, "v")
    }
    command = <<-EOT
      set -euo pipefail
      # a fresh cluster got this manifest at bootstrap: resource version 1, nothing to sync
      v=$(talosctl -n "$CP" -e "$CP" get manifests 99-cilium -o json 2>/dev/null \
        | python3 -c 'import sys, json; print(json.load(sys.stdin)["metadata"]["version"])' || echo 1)
      if [ "$v" -le 1 ]; then echo "cilium manifest v$v: applied at bootstrap, skip"; exit 0; fi
      echo "cilium manifest v$v: syncing"
      talosctl -n "$CP" -e "$CP" upgrade-k8s --to "$K8S" --endpoint "$ENDPOINT" 2>&1 \
        | { grep -vE '^ > |unchanged|skipped' || true; }
    EOT
  }
}
