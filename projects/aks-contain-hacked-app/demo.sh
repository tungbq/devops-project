#!/usr/bin/env bash
# Hacks a shop in a local cluster, contains it, and hacks it again.
# Usage: demo.sh          run everything, then remove the cluster
#        KEEP=1 demo.sh   keep the cluster to look around (remove it with: demo.sh clean)
set -euo pipefail
cd "$(dirname "$0")"
source test/attacks.sh

CLUSTER=contain SHOP=http://127.0.0.1:${SHOP_PORT:-18080} OUTSIDE_NAME=contain-outside
# AKS combines the same versions: Kubernetes 1.36 with Cilium 1.19
NODE=kindest/node:v1.36.4@sha256:099e049362a1526b2db71494e1947aae99bd16290d7c895f2b7ea312e3cbfaed
CILIUM_CHART=1.19.12
state=$(mktemp -d)
export KUBECONFIG=$state/kubeconfig
clean() {
  kind delete cluster -q --name "$CLUSTER"
  docker rm -fv "$OUTSIDE_NAME" >/dev/null 2>&1 || true
  docker rmi -f contain-shop:demo >/dev/null 2>&1 || true
}
if [ "${1:-}" = clean ]; then clean; rm -rf "$state"; exit; fi
trap '[ -n "${KEEP:-}" ] && echo "kept: export KUBECONFIG=$KUBECONFIG" || { clean; rm -rf "$state"; }' EXIT

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
k() { kubectl -n shop "$@"; }
ready() { for name in shop db; do k rollout status "deployment/$name" --timeout=180s >/dev/null; done; }
# Waits until Cilium itself reports that it filters the traffic of every shop pod, in both directions.
# Kubernetes cannot tell: it accepts a policy at once, and the network layer applies it a moment later
enforced() {
  local pods
  for _ in {1..60}; do
    pods=$(kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg endpoint list -o jsonpath='{range [*]}{.status.external-identifiers.k8s-namespace} {.status.external-identifiers.k8s-pod-name} {.status.state} {.status.policy.realized.policy-enabled}{"\n"}{end}' | grep '^shop ')
    if ! grep -qv ' ready both$' <<<"$pods"; then echo "$pods"; return; fi
    sleep 1
  done
  fail "Cilium does not enforce the policies on every pod: $pods"
}
# Buys something as a customer, from outside the cluster, and checks that the order was stored
customer_buys() {
  local before after
  before=$(curl -sSf --retry 5 --retry-all-errors "$SHOP/orders")
  curl -sSf -d "Customer Three" "$SHOP/orders"
  after=$(curl -sSf "$SHOP/orders")
  [ "$after" = $((before + 1)) ] || fail "the order was not stored: $before orders before, $after after"
  echo "$after orders stored"
}
stolen() { docker logs "$OUTSIDE_NAME" 2>/dev/null | grep -c '^stolen:.*Customer One' || true; }

step "Create a cluster with Cilium"
clean 2>/dev/null
kind create cluster -q --name "$CLUSTER" --image "$NODE" --config - <<YAML
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  disableDefaultCNI: true
  kubeProxyMode: none
nodes:
  - role: control-plane
    extraPortMappings:
      - { containerPort: 30080, hostPort: ${SHOP##*:}, listenAddress: 127.0.0.1 }
YAML
# l7Proxy=false: AKS sells policies on web addresses and DNS names as an extra, so the demo cannot use them
helm upgrade --install cilium cilium --repo https://helm.cilium.io --version "$CILIUM_CHART" --namespace kube-system \
  --set kubeProxyReplacement=true --set k8sServiceHost="$CLUSTER-control-plane" --set k8sServicePort=6443 \
  --set ipam.mode=kubernetes --set operator.replicas=1 --set hubble.enabled=false --set envoy.enabled=false \
  --set l7Proxy=false --wait --timeout 5m >/dev/null
kubectl wait node --all --for=condition=Ready --timeout=120s

step "Start the servers outside the cluster"
docker build -q --provenance=false -t contain-shop:demo app >/dev/null
# Not "kind load": older kind versions cannot load images into this newer node
docker save contain-shop:demo | docker exec -i "$CLUSTER-control-plane" ctr -n k8s.io images import - >/dev/null
docker run -d --name "$OUTSIDE_NAME" --network kind --cap-add NET_ADMIN -v "$PWD/test/outside.py:/outside.py:ro" contain-shop:demo \
  sh -c "ip address add 169.254.169.254/32 dev lo && exec python -u /outside.py" >/dev/null
OUTSIDE=$(docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' "$OUTSIDE_NAME")
# The stand-in answers on Azure's metadata address, also when this machine is a cloud server with a real one
docker exec "$CLUSTER-control-plane" ip route add 169.254.169.254/32 via "$OUTSIDE"
echo "metadata stand-in and attacker's server: $OUTSIDE"

step "Start the shop without protection, and another team's database"
kubectl apply -f test/payroll.yaml >/dev/null
kubectl apply -k k8s/unprotected >/dev/null
k create secret generic shop --from-literal=db-password="$(openssl rand -hex 16)" >/dev/null
k create secret generic payment-provider --from-literal=api-key="demo-$(openssl rand -hex 8)" >/dev/null
k expose deployment shop --name=front-door --type=NodePort --port=80 --target-port=8080 \
  --overrides='{"spec":{"ports":[{"port":80,"targetPort":8080,"nodePort":30080}]}}' >/dev/null
ready
kubectl -n payroll rollout status deployment/db --timeout=180s >/dev/null
customer_buys

step "Hack the shop without protection: every attack must work"
RESULTS=$state/before
EXPECT=worked attacks
EXPECT=worked leftovers
[ "$(stolen)" = 1 ] || fail "the attacker's server did not receive the customer data"

step "Contain the shop"
hacked=$(k get pods -o name)
# The network rules come first and alone, because they also lock in the pods that are already hacked
kubectl apply -f k8s/protected/network-policies.yaml
enforced
kubectl apply -k k8s/protected
k delete rolebinding shop-edit
# A replaced pod may keep running for 30 seconds and can still get requests. Kill the old ones and wait until they are gone
# shellcheck disable=SC2086 # one name per word
k delete $hacked --now --ignore-not-found
ready
enforced
customer_buys

step "Hack the shop again: every attack must be blocked"
RESULTS=$state/after
EXPECT=blocked attacks
[ "$(stolen)" = 1 ] || fail "customer data left the cluster"
# Proves that the shop's requests were blocked, and not that the stand-in had stopped
kubectl -n payroll exec deployment/db -- wget -T 5 -qO- --header "Metadata: true" \
  http://169.254.169.254/metadata/identity/oauth2/token | grep -q stand-in || fail "the metadata stand-in no longer answers"
echo "the other team's unprotected pod still reaches the metadata address"

step "If one protection fails, the next one must hold"
token=$(k create token shop)
out=$(hack <<<"TOKEN=$token $READ_SECRETS")
grep -q "timed out" <<<"$out" || fail "the stolen token was not stopped by the network: $out"
echo "a stolen token cannot reach Kubernetes from inside the pod"
[ "$(k auth can-i get secrets --as=system:serviceaccount:shop:shop)" = no ] || fail "the token still has permissions"
echo "the same token has no permissions, wherever it is used"
if out=$(k run rogue --image=contain-shop:demo --privileged 2>&1); then fail "a privileged pod was accepted"; fi
grep -q "violates PodSecurity" <<<"$out" || fail "refused for another reason: $out"
echo "a privileged pod is refused, even for the cluster administrator"

step "What the attacker can still do"
EXPECT=worked leftovers

step "The shop still sells"
customer_buys

step "Result"
printf '%-45s %-8s %s\n' "" before after
paste -d';' "$state/before" "$state/after" | while IFS=';' read -r name before _ after; do
  printf '%-45s %-8s %s\n' "$name" "$before" "$after"
done
