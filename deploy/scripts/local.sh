#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
umask 077
mkdir -p .runtime
export KUBECONFIG="$PWD/.runtime/kind.yaml"
export PATH="$PWD/.runtime/bin:$PATH"
name=brio-portfolio
context=kind-$name
node=kindest/node:v1.36.4@sha256:099e049362a1526b2db71494e1947aae99bd16290d7c895f2b7ea312e3cbfaed
case "${1:-status}" in
  up)
    if ! kind get clusters | grep -qx "$name"; then
      kind create cluster --name "$name" --image "$node" --wait 180s
    else
      kind export kubeconfig --name "$name"
    fi
    for image in postgres:16-alpine redis:7-alpine; do
      docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"
    done
    # Image-specific tags allow repeat deploys to trigger a rolling update only on change.
    build() {
      local app=$1 folder=$2 id
      docker build -t "brio/$app:demo" "$folder" >&2
      id=$(docker image inspect --format '{{.Id}}' "brio/$app:demo")
      id=${id#sha256:}
      docker tag "brio/$app:demo" "brio/$app:${id:0:16}"
      echo "brio/$app:${id:0:16}"
    }
    arus=$(build arus .)
    waspada=$(build waspada waspada-risk)
    # Restrict the archive to the node architecture. A multi-platform index
    # can reference blobs absent from the runner's local containerd store.
    platform=$(docker version --format '{{.Server.Os}}/{{.Server.Arch}}')
    archive=$(mktemp .runtime/images.XXXXXX)
    trap 'rm -f "$archive"' EXIT
    docker image save --platform "$platform" -o "$archive" "$arus" "$waspada" postgres:16-alpine redis:7-alpine
    kind load image-archive --name "$name" "$archive"
    kubectl kustomize deploy/k8s/local | sed -e "s|brio/arus:demo|$arus|" \
      -e "s|brio/waspada:demo|$waspada|" >.runtime/local.yaml
    deploy/scripts/apply.sh "$context" .runtime/local.yaml
    ;;
  status) kubectl --context "$context" -n banking get pods,svc,pvc,pdb ;;
  test) python3 tests/kubernetes.py ;;
  demo) deploy/scripts/forward.sh "$context" ;;
  delete)
    kind delete cluster --name "$name"
    ;;
  *) echo "Usage: $0 up|status|test|demo|delete" >&2; exit 2 ;;
esac
