#!/usr/bin/env bash
set -euo pipefail
context=${1:?Expected cluster context}
k() { kubectl --context "$context" -n banking "$@"; }
cleanup() {
  for pid in ${pids:-}; do kill "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
trap 'exit 0' INT TERM
k port-forward --address 127.0.0.1 svc/arus 18081:8080 &
pids=$!
k port-forward --address 127.0.0.1 svc/waspada 18082:8080 &
pids="$pids $!"
echo "Arus http://127.0.0.1:18081 (operator) | Waspada http://127.0.0.1:18082 (analyst)"
if [[ -t 1 ]]; then
  echo "Password demo untuk kedua aplikasi:"
  k get secret banking-credentials -o jsonpath='{.data.demo}' | base64 -d
  echo
else
  echo "Password command (in another terminal):"
  echo "kubectl --kubeconfig '$KUBECONFIG' -n banking get secret banking-credentials -o jsonpath='{.data.demo}' | base64 -d; echo"
fi
while true; do
  for pid in $pids; do kill -0 "$pid" 2>/dev/null || exit 1; done
  sleep 2
done
