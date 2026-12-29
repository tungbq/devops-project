#!/usr/bin/env bash
# What the Azure DevOps pipelines run, one step per call. The files azure-pipelines*.yml say when.
#   ./pipeline/run.sh install | check | plan | apply | verify | drift
set -euo pipefail
cd "$(dirname "$0")/.."

TERRAFORM=1.17.3
CHECKSUM=c020da3e2b9e6ab1484119034bfe4233aa2b1669fc10e2455edded020ccd0510 # linux_amd64
artifact=${PLAN_FOLDER:-plan}

# The task AzureCLI@2 signs in without a secret and leaves these values.
# With the connection ID, Terraform gets a new token by itself when a long run outlives the first one
sign_in() {
  export ARM_USE_OIDC=true ARM_USE_CLI=false
  export ARM_CLIENT_ID=${servicePrincipalId:?} ARM_TENANT_ID=${tenantId:?}
  export ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID=${AZURESUBSCRIPTION_SERVICE_CONNECTION_ID:?}
  printf '%s' "${SETTINGS:?}" >terraform/settings.auto.tfvars.json
  terraform -chdir=terraform init -input=false -backend-config="storage_account_name=${STATE_ACCOUNT:?}"
}

# Sets $changes to true or false. Reading only: no lock, because this identity cannot write to the state
make_plan() {
  local result=0
  terraform -chdir=terraform plan -input=false -lock=false -detailed-exitcode -out=tfplan || result=$?
  case $result in
    0) changes=false ;;
    2) changes=true ;;
    *) exit "$result" ;;
  esac
}

case "${1:-}" in
  install)
    curl -fsSLo /tmp/terraform.zip "https://releases.hashicorp.com/terraform/$TERRAFORM/terraform_${TERRAFORM}_linux_amd64.zip"
    echo "$CHECKSUM  /tmp/terraform.zip" | sha256sum --check
    sudo unzip -qo /tmp/terraform.zip terraform -d /usr/local/bin ;;

  check)
    terraform fmt -check -recursive
    for part in bootstrap terraform; do
      terraform -chdir="$part" init -backend=false -input=false
      terraform -chdir="$part" validate
      terraform -chdir="$part" test
    done ;;

  plan)
    sign_in
    make_plan
    echo "##vso[task.setvariable variable=changes;isOutput=true]$changes"
    # The lock file goes along, so that apply uses the very same provider versions
    mkdir -p "$artifact"
    cp terraform/tfplan terraform/.terraform.lock.hcl "$artifact/" ;;

  apply)
    cp "$artifact/tfplan" "$artifact/.terraform.lock.hcl" terraform/
    sign_in
    terraform -chdir=terraform apply -input=false tfplan ;; # the approved plan, not a new one

  verify)
    sign_in
    terraform -chdir=terraform output -json expected >expected.json
    ./verify.sh expected.json ;;

  drift)
    sign_in
    make_plan
    if [ "$changes" = true ]; then
      echo "##vso[task.logissue type=error]Azure is not what main says. Somebody changed it by hand, or a change was not applied. See the plan above."
      exit 1
    fi
    echo "No drift: Azure is exactly what main says." ;;

  *) sed -n '3s/^# *//p' "$0" >&2; exit 2 ;;
esac
