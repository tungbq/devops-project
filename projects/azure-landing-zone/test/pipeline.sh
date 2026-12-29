#!/usr/bin/env bash
# Runs pipeline/run.sh and remove.sh with a stand-in for Terraform that writes down what it was asked to do
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/project/bootstrap" "$work/project/terraform"
cp -r pipeline remove.sh "$work/project/"
cat >"$work/bin/terraform" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
case "$*" in
  *" plan "*) echo "new plan" >terraform/tfplan; echo lock >terraform/.terraform.lock.hcl; exit "$PLAN_RESULT" ;;
  *" apply "*) cp terraform/tfplan "$CALLS.applied" ;;
  *"output -raw state_account") echo stlzstate ;;
  *"output -raw settings") echo '{"name": "lz"}' ;;
esac
EOF
chmod +x "$work/bin/terraform"

# What the task AzureCLI@2 and bootstrap provide
export PATH="$work/bin:$PATH" CALLS="$work/calls" PLAN_FOLDER="$work/artifact" PLAN_RESULT=0
export servicePrincipalId=client tenantId=tenant AZURESUBSCRIPTION_SERVICE_CONNECTION_ID=connection SETTINGS='{"name":"lz"}' STATE_ACCOUNT=stlzstate
fail() { echo "FAILED: $*" >&2; exit 1; }
run() { : >"$CALLS"; "$work/project/pipeline/run.sh" "$1" >"$work/output" 2>&1; }

PLAN_RESULT=2 run plan || fail "a plan with changes is not an error"
grep -q 'variable=changes;isOutput=true]true' "$work/output" || fail "the pipeline does not hear about changes"
for file in tfplan .terraform.lock.hcl; do [ -f "$PLAN_FOLDER/$file" ] || fail "$file was not kept for the apply"; done
echo "ok      a plan with changes goes to the approval"

PLAN_RESULT=0 run plan || fail "a plan without changes is not an error"
grep -q 'variable=changes;isOutput=true]false' "$work/output" || fail "the pipeline would ask for an approval of nothing"
echo "ok      a plan without changes asks nobody"

if PLAN_RESULT=1 run plan; then fail "a broken plan was accepted"; fi
echo "ok      a broken plan stops the pipeline"

echo "approved plan" >"$PLAN_FOLDER/tfplan"
run apply || fail "apply does not work"
if grep -q ' plan ' "$CALLS" || ! grep -q ' apply -input=false tfplan$' "$CALLS" || [ "$(cat "$CALLS.applied")" != "approved plan" ]; then
  fail "not exactly the approved plan was applied"
fi
echo "ok      exactly the approved plan is applied"

rm "$PLAN_FOLDER/tfplan"
if run apply; then fail "applied without an approved plan"; fi
echo "ok      nothing is applied without a plan"

PLAN_RESULT=0 run drift || fail "drift was reported without a change"
if PLAN_RESULT=2 run drift; then fail "drift was not reported"; fi
echo "ok      a change by hand is reported as drift"

# Removing: ask first, keep the state readable until the end
cd "$work/project"
touch bootstrap/backend.tf
: >"$CALLS"
if echo no | ./remove.sh >/dev/null 2>&1 || grep -q destroy "$CALLS"; then fail "removed without a confirmation"; fi
: >"$CALLS"
echo lz | ./remove.sh >/dev/null || fail "remove.sh does not work"
order=$(grep -oE 'terraform destroy|bootstrap init .*-migrate-state|bootstrap destroy' "$CALLS" | cut -d' ' -f1,2 | paste -sd, -)
[ "$order" = "terraform destroy,bootstrap init,bootstrap destroy" ] || fail "wrong order: $order"
[ ! -f bootstrap/backend.tf ] || fail "bootstrap would delete the storage account that holds its own state"
echo "ok      remove.sh asks first, and removes in the right order"
