#!/bin/bash
# Measurements for the article. Run after terraform apply.
set -uo pipefail
RAW=$(cd "$(dirname "$0")" && pwd)
cd "$RAW/../../.out"
H="kubectl --kubeconfig kubeconfig-hz"; D="kubectl --kubeconfig kubeconfig-do"
sec(){ echo; echo "########## $* ($(date +%T))"; }

sec health
for c in hz do; do
  until [ "$(kubectl --kubeconfig kubeconfig-$c get nodes --no-headers 2>/dev/null | grep -c ' Ready')" = 3 ]; do sleep 10; done
  kubectl --kubeconfig kubeconfig-$c get nodes -o wide
  KUBECONFIG=kubeconfig-$c cilium status --wait --wait-duration 10m | tail -25
done
for c in hz do; do KUBECONFIG=kubeconfig-$c cilium clustermesh status --wait --wait-duration 10m; done

sec deploy
for c in hz do; do kubectl --kubeconfig kubeconfig-$c apply -f $RAW/mesh-test.yaml; done
for c in hz do; do kubectl --kubeconfig kubeconfig-$c -n mesh-test rollout status deploy/echo deploy/tools --timeout=5m; done
for c in hz do; do kubectl --kubeconfig kubeconfig-$c -n mesh-test get pods -o wide; done
TH=$($H -n mesh-test get pod -l app=tools -o name | head -1); TD=$($D -n mesh-test get pod -l app=tools -o name | head -1)
IPH=$($H -n mesh-test get $TH -o jsonpath='{.status.podIP}'); IPD=$($D -n mesh-test get $TD -o jsonpath='{.status.podIP}')
echo "tools hz=$IPH do=$IPD"
EH="$H -n mesh-test exec $TH --"; ED="$D -n mesh-test exec $TD --"

sec globalservice from hz
$EH sh -c 'for i in $(seq 40); do curl -s --max-time 2 echo | grep Hostname; done | sort | uniq -c'
sec globalservice from do
$ED sh -c 'for i in $(seq 40); do curl -s --max-time 2 echo | grep Hostname; done | sort | uniq -c'
sec service list hz
$H -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg service list | grep -A6 "$( $H -n mesh-test get svc echo -o jsonpath='{.spec.clusterIP}')" | head -8

sec latency pod-to-pod hz-do
$EH ping -c 30 -i 0.2 $IPD | tail -2
sec latency pod-to-pod inside hz
ECH=$($H -n mesh-test get pod -l app=echo -o jsonpath='{.items[0].status.podIP}')
$EH ping -c 30 -i 0.2 $ECH | tail -2
sec http latency hz-do
$EH sh -c "for i in \$(seq 20); do curl -s -o /dev/null -w '%{time_total}\n' http://$($D -n mesh-test get pod -l app=echo -o jsonpath='{.items[0].status.podIP}'); done" | sort -n | awk '{a[NR]=$1} END{print "min",a[1],"median",a[int(NR/2)],"max",a[NR]}'

sec mtu
$EH ip -o link show eth0
for s in 1342 1343 1400; do echo "-- size $s"; $EH ping -M do -c 2 -W 2 -s $s $IPD 2>&1 | tail -2; done

sec iperf hz-do pod-to-pod
$EH iperf3 -c $IPD -t 15 -P 1 | tail -4
$EH iperf3 -c $IPD -t 15 -P 4 | tail -4
$EH iperf3 -c $IPD -t 15 -R | tail -4
sec iperf gw-gw through tunnel and over internet
cd ..; GHZ=$(terraform output -json gateways | python3 -c 'import sys,json;print(json.load(sys.stdin)["hz"]["public"])'); GDO=$(terraform output -json gateways | python3 -c 'import sys,json;print(json.load(sys.stdin)["do"]["public"])'); cd .out
S="ssh -i ${SSH_KEY:-~/.ssh/id_ed25519} -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
for g in $GHZ $GDO; do $S root@$g 'DEBIAN_FRONTEND=noninteractive apt-get install -y -qq iperf3 >/dev/null 2>&1; iperf3 -s -D'; done
echo "-- tunnel (192.168.99.2)"; $S root@$GHZ "iperf3 -c 192.168.99.2 -t 15 | tail -3"
echo "-- internet (public)"; $S root@$GHZ "iperf3 -c $GDO -t 15 | tail -3"
echo "-- gw ping tunnel"; $S root@$GHZ "ping -c 20 -i 0.2 192.168.99.2 | tail -1"
echo "-- gw cpu"; $S root@$GDO "nproc; free -m | head -2"
