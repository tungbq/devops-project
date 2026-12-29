#!/usr/bin/env bash
# Removes everything this project created: first what costs money, then the pipeline, the project in
# Azure DevOps, the groups and the state. Run it as the person who ran bootstrap.
set -euo pipefail
cd "$(dirname "$0")"

account=$(terraform -chdir=bootstrap output -raw state_account)
name=$(terraform -chdir=bootstrap output -raw settings | jq -r .name)
echo "This deletes the landing zone \"$name\", all key vaults in it, and the Azure DevOps project with its code."
read -r -p "Type $name to go on: " answer
[ "$answer" = "$name" ] || { echo "Nothing was removed." >&2; exit 1; }

terraform -chdir=bootstrap output -raw settings >terraform/settings.auto.tfvars.json
terraform -chdir=terraform init -input=false -reconfigure -backend-config="storage_account_name=$account"
terraform -chdir=terraform destroy -input=false -auto-approve

# The state of bootstrap lives in the storage account that goes now, so it comes back to this machine first
if [ -f bootstrap/backend.tf ]; then
  mv bootstrap/backend.tf bootstrap/backend.tf.removed
  terraform -chdir=bootstrap init -input=false -migrate-state -force-copy
fi
terraform -chdir=bootstrap destroy -input=false -auto-approve
echo "Removed. Check with: az group list --tag Project=$name --output table"
