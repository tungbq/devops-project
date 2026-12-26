#!/usr/bin/env bash
# Creates a cluster that only runs signed images, then tries to get other images in.
# Usage: demo.sh          run everything, then remove the cluster
#        KEEP=1 demo.sh   keep the cluster to look around (remove it with: demo.sh clean)
set -euo pipefail
cd "$(dirname "$0")"

CLUSTER=signed-images REGISTRY=registry:5000 LOCAL=127.0.0.1:${REGISTRY_PORT:-5001}
KYVERNO_CHART=3.10.0
state=$(mktemp -d)
export KUBECONFIG=$state/kubeconfig KEYS=$state/release COSIGN_PASSWORD=demo-only
export NETWORK=kind CA_FILE=$state/registry.crt
clean() {
  kind delete cluster -q --name "$CLUSTER"
  docker rm -fv "$CLUSTER-registry" >/dev/null 2>&1 || true
  docker images -q "$LOCAL/*" | sort -u | xargs -r docker rmi -f >/dev/null
}
if [ "${1:-}" = clean ]; then clean; exit; fi
trap '[ -n "${KEEP:-}" ] && echo "kept: export KUBECONFIG=$KUBECONFIG" || { clean; rm -rf "$state"; }' EXIT

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
k() { kubectl -n shop "$@"; }
# cosign <key folder> <arguments>
cosign() {
  docker run --rm --network kind -u "$(id -u)" -e COSIGN_PASSWORD -e HOME=/tmp -e SSL_CERT_FILE=/ca.crt -v "$CA_FILE:/ca.crt:ro" \
    -v "$1:/keys" -w /keys ghcr.io/sigstore/cosign/cosign:v3.1.7 "${@:2}" 2>/dev/null
}
new_key() { mkdir -p "$1"; cosign "$1" generate-key-pair; }
release() { PUSH_AS=$LOCAL/$2 ./release.sh "$1" "$REGISTRY/$2"; }
push_unsigned() { docker build -q --provenance=false -t "$LOCAL/$1" - <<<"FROM $LOCAL/shop:1.0
LABEL note=$RANDOM" >/dev/null; docker push -q "$LOCAL/$1" >/dev/null; }
# refused "<expected reason>" <command that must be denied by the policy>
refused() {
  local reason=$1 out; shift
  if out=$("$@" 2>&1); then fail "it was accepted"; fi
  grep -q "$reason" <<<"$out" || fail "refused for another reason: $out"
  echo "refused: $reason"
}

step "Create the cluster, a registry and Kyverno"
clean 2>/dev/null
kind create cluster -q --name "$CLUSTER" --wait 120s --config - <<'YAML'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
containerdConfigPatches:
  - |-
    [plugins."io.containerd.cri.v1.images".registry]
      config_path = "/etc/containerd/certs.d"
YAML
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=demo registry" -addext "subjectAltName=DNS:${REGISTRY%:*}" \
  -keyout "$state/registry.key" -out "$CA_FILE" 2>/dev/null
docker create --name "$CLUSTER-registry" --network kind --network-alias "${REGISTRY%:*}" -p "$LOCAL:5000" \
  -e REGISTRY_HTTP_TLS_CERTIFICATE=/registry.crt -e REGISTRY_HTTP_TLS_KEY=/registry.key registry:3 >/dev/null
docker cp -q "$CA_FILE" "$CLUSTER-registry:/registry.crt"
docker cp -q "$state/registry.key" "$CLUSTER-registry:/registry.key"
docker start "$CLUSTER-registry" >/dev/null
docker exec -i "$CLUSTER-control-plane" sh -c "mkdir -p /etc/containerd/certs.d/$REGISTRY &&
  cat > /etc/containerd/certs.d/$REGISTRY/ca.crt" < "$CA_FILE"
helm upgrade --install kyverno kyverno --repo https://kyverno.github.io/kyverno --version "$KYVERNO_CHART" \
  --namespace kyverno --create-namespace --wait --timeout 5m --set-file global.caCertificates.data="$CA_FILE" \
  --set reportsController.enabled=false --set backgroundController.enabled=false --set cleanupController.enabled=false >/dev/null 2>"$state/helm.log" || { cat "$state/helm.log"; exit 1; }

step "Require signed images in the shop namespace"
new_key "$KEYS"
awk -v registry="$REGISTRY" -v key="$KEYS/cosign.pub" '
  /^ *PUBLIC_KEY$/ { pad = $0; sub(/PUBLIC_KEY/, "", pad); while ((getline line < key) > 0) print pad line; next }
  { gsub(/REGISTRY/, registry); print }' policy.yaml | kubectl apply -f -
kubectl wait --for=jsonpath='{.status.conditionStatus.ready}'=true ivpol/signed-images vpol/own-registry-only --timeout=60s >/dev/null
kubectl create namespace shop >/dev/null
kubectl label namespace shop images=signed-only >/dev/null

step "Release the app and run it"
release app shop:1.0
k create deployment shop --image="$REGISTRY/shop:1.0" >/dev/null
k rollout status deployment/shop --timeout=120s

step "The pipeline refuses an image with known vulnerabilities"
mkdir "$state/old" && echo 'FROM alpine:3.15.0' > "$state/old/Dockerfile"
if release "$state/old" old:1.0; then fail "a vulnerable image was released"; fi

step "Someone pushes to the registry without the pipeline"
push_unsigned rogue:1.0
refused "not signed by the release pipeline" k run rogue --image="$REGISTRY/rogue:1.0"

step "Someone signs with their own key"
new_key "$state/attacker"
KEYS=$state/attacker release app stolen:1.0 >/dev/null
refused "not signed by the release pipeline" k run stolen --image="$REGISTRY/stolen:1.0"

step "Someone signs with the right key, but skips the pipeline's SBOM"
push_unsigned nosbom:1.0
cosign "$KEYS" signing-config create --out signing.json
cosign "$KEYS" sign --yes --key cosign.key --signing-config signing.json "$REGISTRY/nosbom:1.0"
refused "no signed SBOM" k run nosbom --image="$REGISTRY/nosbom:1.0"

step "Someone replaces the content behind a signed tag"
release app moved:1.0 >/dev/null
k run before --image="$REGISTRY/moved:1.0" >/dev/null && echo "accepted while it was the signed content"
push_unsigned moved:1.0
refused "not signed by the release pipeline" k run after --image="$REGISTRY/moved:1.0"

step "Other ways in"
refused "images must come from" k run hub --image=busybox:1.37
refused "not signed by the release pipeline" k run init --image="$REGISTRY/shop:1.0" \
  --overrides='{"spec":{"initContainers":[{"name":"x","image":"'"$REGISTRY"'/rogue:1.0"}]}}'
refused "not signed by the release pipeline" k debug before --profile=general --image="$REGISTRY/rogue:1.0"
refused "not signed by the release pipeline" k set image deployment/shop "*=$REGISTRY/rogue:1.0"

step "The released app is still running"
k rollout status deployment/shop --timeout=60s
k exec deploy/shop -- python -c "import urllib.request as u; print(u.urlopen('http://127.0.0.1:8080').read().decode().strip())"
