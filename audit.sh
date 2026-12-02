#!/bin/bash
# Leftover audit for the talos-mesh sandbox. Run after `terraform destroy`.
# Lists every billable resource type in the Hetzner project and the DO team via the APIs,
# regardless of terraform state. Exit code 1 if anything is left
# (the DO region default VPC is ignored: it is free and cannot be deleted).
#
# Needs HCLOUD_TOKEN and DIGITALOCEAN_TOKEN in env (sourced from ~/.tfenv if present).
set -uo pipefail
[ -f ~/.tfenv ] && { set -a; source ~/.tfenv; set +a; }

left=0
report() { # name, json-array-of-labels
  local n; n=$(python3 -c 'import sys,json;print(len(json.loads(sys.argv[1])))' "$2")
  printf "%-16s %s %s\n" "$1" "$n" "$2"
  left=$((left + n))
}

hc() { curl -sS --retry 3 -H "Authorization: Bearer $HCLOUD_TOKEN" "https://api.hetzner.cloud/v1/$1"; }
dc() { curl -sS --retry 3 -H "Authorization: Bearer $DIGITALOCEAN_TOKEN" "https://api.digitalocean.com/v2/$1"; }
pick() { python3 -c "import sys,json;d=json.load(sys.stdin)['$1'];print(json.dumps([$2 for x in d $3]))"; }

echo "== Hetzner"
for t in servers networks firewalls primary_ips floating_ips volumes load_balancers ssh_keys certificates placement_groups; do
  report "$t" "$(hc "$t?per_page=50" | pick "$t" "x.get('name') or x.get('ip')" "")"
done
report snapshots "$(hc 'images?type=snapshot&per_page=50' | pick images "x['description']" "")"

echo "== DigitalOcean"
report droplets       "$(dc 'droplets?per_page=200'       | pick droplets       "x['name']" "")"
report custom_images  "$(dc 'images?private=true&per_page=200' | pick images    "x['name']" "")"
report snapshots      "$(dc 'snapshots?per_page=200'      | pick snapshots      "x['name']" "")"
report volumes        "$(dc 'volumes?per_page=200'        | pick volumes        "x['name']" "")"
report reserved_ips   "$(dc 'reserved_ips?per_page=200'   | pick reserved_ips   "x['ip']" "")"
report load_balancers "$(dc 'load_balancers?per_page=200' | pick load_balancers "x['name']" "")"
report firewalls      "$(dc 'firewalls?per_page=200'      | pick firewalls      "x['name']" "")"
report vpcs           "$(dc 'vpcs?per_page=200'           | pick vpcs           "x['name']" "if not x['default']")"
report ssh_keys       "$(dc 'account/keys?per_page=200'   | pick ssh_keys       "x['name']" "")"
report tags           "$(dc 'tags?per_page=200'           | pick tags           "x['name']" "")"

if [ "$left" -gt 0 ]; then echo "LEFTOVERS: $left"; exit 1; fi
echo "CLEAN"
