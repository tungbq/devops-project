#!/usr/bin/env bash
# Runs the whole delivery on a local kind cluster and proves that drift is reverted.
# Usage: ./demo.sh          run the demo (keeps the cluster)
#        ./demo.sh clean    delete the cluster
set -euo pipefail
cd "$(dirname "$0")"

CLUSTER=gitops-demo
IMAGE=ghcr.io/tungbq/gitops-demo:demo
REPO_URL=${REPO_URL:-https://github.com/tungbq/devops-project.git}
REVISION=${REVISION:-main}
ARGOCD_VERSION=${ARGOCD_VERSION:-v3.6.7}
export KUBECONFIG="${KUBECONFIG_FILE:-$PWD/.kubeconfig}"

if [ "${1:-}" = "clean" ]; then
  kind delete cluster --name "$CLUSTER"
  rm -f "$KUBECONFIG"
  exit 0
fi

step() { printf '\n==> %s\n' "$*"; }

# Wait until the command in $2.. prints the value in $1
expect() {
  local want=$1 got=""
  shift
  for _ in $(seq 60); do
    got=$("$@" 2>/dev/null || true)
    [ "$got" = "$want" ] && return 0
    sleep 5
  done
  echo "timed out: wanted '$want', got '$got' from: $*" >&2
  return 1
}

step "Cluster"
kind get clusters | grep -qx "$CLUSTER" || kind create cluster --name "$CLUSTER" --wait 120s
kind export kubeconfig --name "$CLUSTER"

step "Image"
docker build --provenance=false --build-arg APP_VERSION=demo -t "$IMAGE" .
kind load docker-image "$IMAGE" --name "$CLUSTER"

step "Argo CD $ARGOCD_VERSION"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
manifest=$(mktemp)
trap 'rm -f "$manifest"' EXIT
curl -fsSL --retry 5 --retry-all-errors -o "$manifest" \
  "https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml"
kubectl apply -n argocd --server-side --force-conflicts -f "$manifest" >/dev/null
kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

step "Application from $REPO_URL at $REVISION"
sed -e "s|repoURL: .*|repoURL: $REPO_URL|" -e "s|targetRevision: .*|targetRevision: $REVISION|" argocd/application.yaml |
  kubectl apply -f -
# The demo runs the image built above instead of a published one
kubectl -n argocd patch application gitops-demo --type merge \
  -p '{"spec":{"source":{"helm":{"parameters":[{"name":"image.tag","value":"demo"}]}}}}'

expect Synced kubectl -n argocd get application gitops-demo -o 'jsonpath={.status.sync.status}'
expect Healthy kubectl -n argocd get application gitops-demo -o 'jsonpath={.status.health.status}'
kubectl -n demo rollout status deploy/gitops-demo --timeout=180s

step "The service answers"
kubectl -n demo exec deploy/gitops-demo -- wget -qO- http://gitops-demo/
echo

step "Drift: scale by hand to 5 replicas, Argo CD puts back 2"
kubectl -n demo scale deploy/gitops-demo --replicas=5
expect 2 kubectl -n demo get deploy gitops-demo -o 'jsonpath={.spec.replicas}'
echo "reverted to 2 replicas"

step "Done. Remove the cluster with: ./demo.sh clean"
