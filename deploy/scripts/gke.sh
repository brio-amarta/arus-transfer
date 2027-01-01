#!/usr/bin/env bash
# Default action only renders manifests. No cloud access without an explicit deploy/demo action.
set -euo pipefail
cd "$(dirname "$0")/../.."
umask 077
mkdir -p .runtime
export KUBECONFIG="$PWD/.runtime/gke.yaml"
export PATH="$PWD/.runtime/bin:$PATH"
render() {
  kubectl kustomize deploy/k8s/gke | sed -e "s|registry.invalid/banking/arus:release|$1|g" \
      -e "s|registry.invalid/banking/waspada:release|$2|g" > .runtime/gke-release.yaml
  grep -Fq "image: $1" .runtime/gke-release.yaml
  grep -Fq "image: $2" .runtime/gke-release.yaml
  if grep -q registry.invalid .runtime/gke-release.yaml; then exit 1; fi
}
case "${1:-render}" in
  render)
    repo=asia-southeast2-docker.pkg.dev/brio-demo-test/brio-banking
    render "$repo/arus:preview" "$repo/waspada:preview"
    echo 'Generated .runtime/gke-release.yaml with sample image URLs (offline)'
    exit 0 ;;
  deploy|demo) ;;
  *) echo "Usage: $0 render|deploy|demo" >&2; exit 2 ;;
esac
tfout() { terraform -chdir=deploy/terraform output -raw "$1"; }
project=$(tfout project_id)
cluster=$(tfout cluster)
region=$(tfout region)
registry=$(tfout registry)
[[ "$project" == "${TF_VAR_project_id:?Set TF_VAR_project_id to the target sandbox project}" ]]
context="gke_${project}_${region}_${cluster}"
gcloud container clusters get-credentials "$cluster" --region "$region" --project "$project"
[[ "$(kubectl config current-context)" == "$context" ]]
if [[ "$1" == demo ]]; then exec deploy/scripts/forward.sh "$context"; fi
tag="$(date -u +%Y%m%d%H%M%S)-$(openssl rand -hex 4)"
# Requires Docker authentication for the regional Artifact Registry host.
for app in arus waspada; do
  folder=.
  if [[ "$app" == waspada ]]; then folder=waspada-risk; fi
  docker buildx build --platform linux/amd64 --push -t "$registry/$app:$tag" "$folder"
done
render "$registry/arus:$tag" "$registry/waspada:$tag"
deploy/scripts/apply.sh "$context" .runtime/gke-release.yaml
