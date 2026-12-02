#!/bin/bash
RAW=$(cd "$(dirname "$0")" && pwd)
cd "$RAW/../../.out"
H="kubectl --kubeconfig kubeconfig-hz"; D="kubectl --kubeconfig kubeconfig-do"
TH=$($H -n mesh-test get pod -l app=tools -o name | head -1)
E=$($D -n mesh-test get pod -l app=echo -o jsonpath='{.items[0].status.podIP}')
echo "target $E"
exec $H -n mesh-test exec $TH -- sh -c "while true; do t=\$(date +%T); if curl -s -o /dev/null --max-time 1 http://$E; then echo \"\$t ok\"; else echo \"\$t FAIL\"; fi; sleep 0.5; done"
