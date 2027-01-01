#!/usr/bin/env bash
# Called by local.sh or gke.sh after selecting an isolated kubeconfig.
set -euo pipefail
: "${KUBECONFIG:?Missing dedicated kubeconfig}"
target=${1:?Expected context}
manifest=${2:?Path to rendered manifest}
[[ "$(kubectl config current-context)" == "$target" ]] || { echo 'Unexpected cluster' >&2; exit 1; }
kubectl create namespace banking --dry-run=client -o yaml | kubectl apply -f -
if [[ -z "$(kubectl -n banking get secret banking-credentials --ignore-not-found -o name)" ]]; then
  if [[ -n "$(kubectl -n banking get pvc -o name)" ]]; then
    echo 'Existing volumes detected. Restore the original Secret before deploying.' >&2
    exit 1
  fi
  # No credential on disk, in command arguments or in the rendered manifest.
  for key in demo risk arus-db waspada-db redis; do
    printf '%s=%s\n' "$key" "$(openssl rand -hex 18)"
  done | kubectl -n banking create secret generic banking-credentials --from-env-file=/dev/stdin
fi
kubectl apply -f "$manifest"
for workload in statefulset/arus-db statefulset/waspada-db statefulset/velocity deployment/waspada deployment/arus; do
  kubectl -n banking rollout status "$workload" --timeout=12m
done
kubectl -n banking get pods,pvc,services
