#!/usr/bin/env bash
# Runs verify.sh against a stand-in for the Azure CLI: first a correct landing zone, then one fault at a time
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export AZ_CALLS=$work/calls AZ_EXPECTED=$PWD/test/expected.json POLICY_TRIES=1 POLICY_PAUSE=0
fail() { echo "FAILED: $*" >&2; cat "$work/output" >&2; exit 1; }
verify() { : >"$AZ_CALLS"; PATH="$PWD/test:$PATH" BREAK=$1 ./verify.sh "$AZ_EXPECTED" >"$work/output" 2>&1; }

verify "" || fail "a correct landing zone was not accepted"
checks=$(grep -c '^  ok ' "$work/output")
echo "ok      correct landing zone: $checks checks"

POLICY_TRIES=9 verify policy-slow || fail "did not wait until the new policies work"
echo "ok      waits for policies that are not active yet"

# fault | the check that must notice it. Another check failing instead is not good enough
while IFS='|' read -r fault message; do
  if verify "$fault"; then fail "$fault was not noticed"; fi
  grep -q "FAIL .*$message" "$work/output" || fail "$fault was noticed by the wrong check"
  echo "caught  $fault"
done <<'EOF'
vault-public|answered a request from the internet
vault-reached|was not refused by the network
endpoint-pending|has an approved private endpoint
dns-wrong|private DNS sends
dns-link-missing|is not linked to the private DNS zone
log-off|writes its access log
peering-one-way|is connected to the hub
subnet-open|every subnet of
route-internet|has no direct way to the internet
public-ip|no public address in
policy-missing|no-public-storage: expected
policy-audits|no-public-vault: expected
policy-refuses-everything|a correct request is allowed
plan-can-write|the plan identity can only read
apply-is-owner|the apply identity is not Owner
role-limit-missing|is limited in the roles
app-can-write|the app identity only reads secrets
person-has-role|not to people
no-rights|no public address in
EOF

# The look from inside: a machine that must always be deleted again
inside() { : >"$AZ_CALLS"; PATH="$PWD/test:$PATH" BREAK=$1 TRIES=2 PAUSE=0 ./verify-inside.sh "$AZ_EXPECTED" >"$work/output" 2>&1; }
inside "" || fail "a correct landing zone was not accepted from inside"
echo "ok      look from inside"
for fault in inside-dns inside-internet inside-silent; do
  if inside "$fault"; then fail "$fault was not noticed"; fi
  grep -q '^group delete .*rg-lz-inside-check' "$AZ_CALLS" || fail "the machine was not deleted after $fault"
  echo "caught  $fault"
done
if grep -E '^vm create' "$AZ_CALLS" | grep -qv -- '--public-ip-address  --nsg'; then fail "the machine got a public address"; fi
