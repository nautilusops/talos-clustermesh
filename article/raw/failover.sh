#!/bin/bash
# Failover and upgrade checks. Run after run.sh.
set -uo pipefail
RAW=$(cd "$(dirname "$0")" && pwd)
cd "$RAW/../../.out"
H="kubectl --kubeconfig kubeconfig-hz"; D="kubectl --kubeconfig kubeconfig-do"
sec(){ echo; echo "########## $* ($(date +%T))"; }
TH=$($H -n mesh-test get pod -l app=tools -o name | head -1)
EH="$H -n mesh-test exec $TH --"
dist(){ $EH sh -c 'for i in $(seq 20); do curl -s --max-time 2 echo | grep Hostname || echo FAIL; done | sort | uniq -c'; }
cd ..; GHZ=$(terraform output -json gateways | python3 -c 'import sys,json;print(json.load(sys.stdin)["hz"]["public"])'); cd .out
S="ssh -i ${SSH_KEY:-~/.ssh/id_ed25519} -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
echo "hz pods:"; $H -n mesh-test get pod -l app=echo -o name; echo "do pods:"; $D -n mesh-test get pod -l app=echo -o name

sec 1. hz echo scaled to 0 - all traffic must go to do
$H -n mesh-test scale deploy/echo --replicas=0; $H -n mesh-test wait --for=delete pod -l app=echo --timeout=60s; sleep 3
dist
$H -n mesh-test scale deploy/echo --replicas=2; $H -n mesh-test rollout status deploy/echo; sleep 5

sec 2. tunnel down on gw-hz - what does hz see
$S root@$GHZ 'systemctl stop wg-quick@wg0'; T0=$(date +%s)
for i in 1 2 3 4 5 6; do echo "-- t+$(( $(date +%s)-T0 ))s"; dist; sleep 20; done
KUBECONFIG=kubeconfig-hz cilium clustermesh status 2>&1 | tail -8

sec 3. tunnel back up - recovery
$S root@$GHZ 'systemctl start wg-quick@wg0'; T0=$(date +%s)
until KUBECONFIG=kubeconfig-hz cilium clustermesh status 2>&1 | grep -q "3/3 connected"; do sleep 5; done
echo "mesh reconnected after $(( $(date +%s)-T0 ))s"; dist
