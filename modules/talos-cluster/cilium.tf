# Cilium instead of kube-proxy, as a Talos inline manifest:
# https://docs.siderolabs.com/kubernetes-guides/cni/deploying-cilium#method-4-helm-manifests-inline-install
#
# Certificates are issued in-cluster by certgen (method: cronJob) from the shared CA in tls.ca.
# So rendering is deterministic (no genCA/genSignedCert on every plan),
# and clusters trust each other without any manual certificate exchange.

locals {
  cilium_values = {
    cluster = {
      name = var.name
      id   = var.cluster_id
    }

    ipam                 = { mode = "kubernetes" }
    kubeProxyReplacement = true
    k8sServiceHost       = "localhost" # KubePrism
    k8sServicePort       = 7445
    MTU                  = var.cilium_mtu

    tls = {
      ca = {
        cert = base64encode(var.cilium_ca.cert)
        key  = base64encode(var.cilium_ca.key)
      }
    }

    hubble = {
      tls = { auto = { method = "cronJob" } }
    }

    clustermesh = {
      useAPIServer                       = true
      enableEndpointSliceSynchronization = true
      apiserver = {
        service = { type = "NodePort", nodePort = var.clustermesh_port }
        tls     = { auto = { method = "cronJob" } }
      }
      config = {
        enabled = true
        clusters = {
          for r in var.remote_clusters : r.name => {
            port = var.clustermesh_port
            ips  = r.ips
          }
        }
      }
    }

    # Talos: cgroup is already mounted, no SYS_MODULE
    cgroup = {
      autoMount = { enabled = false }
      hostRoot  = "/sys/fs/cgroup"
    }
    securityContext = {
      capabilities = {
        ciliumAgent      = ["CHOWN", "KILL", "NET_ADMIN", "NET_RAW", "IPC_LOCK", "SYS_ADMIN", "SYS_RESOURCE", "DAC_OVERRIDE", "FOWNER", "SETGID", "SETUID"]
        cleanCiliumState = ["NET_ADMIN", "SYS_ADMIN", "SYS_RESOURCE"]
      }
    }
  }
}

data "helm_template" "cilium" {
  name         = "cilium"
  chart        = "cilium"
  repository   = "https://helm.cilium.io/"
  version      = var.cilium_version
  namespace    = "kube-system"
  kube_version = trimprefix(var.kubernetes_version, "v")

  values = [yamlencode(local.cilium_values)]
}

locals {
  cilium_patch = yamlencode(merge(local.doc, {
    kind     = "KubeInlineManifestConfig"
    name     = "cilium"
    manifest = data.helm_template.cilium.manifest
  }))
}
