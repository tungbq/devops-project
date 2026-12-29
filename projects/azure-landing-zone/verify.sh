#!/usr/bin/env bash
# Asks Azure whether the landing zone really behaves as designed. Only reads, creates nothing.
#   terraform -chdir=terraform output -json expected > expected.json && ./verify.sh expected.json
# Needs the Reader role, and a computer outside the network, to see that the outside is refused.
set -euo pipefail

expected=$(cat "${1:?Usage: ./verify.sh expected.json}")
get() { jq -r "$1" <<<"$expected"; }
name=$(get .name) platform=$(get .platform) workload=$(get .workload)

failed=0
ok() { printf '  ok    %s\n' "$*"; }
bad() { printf '  FAIL  %s\n' "$*"; failed=$((failed + 1)); }
# same <what is checked> <expected> <actual>
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: expected \"$2\", found \"$3\""; fi; }
lines() { sort -u | paste -sd, -; }
# Some checks expect an empty answer. A question that failed must not look like one
az() { command az "$@" || echo "az-failed"; }

check_vault() { # check_vault <spoke as JSON>
  local vault id endpoint state answer address record
  vault=$(jq -r .key_vault_name <<<"$1") id=$(jq -r .key_vault_id <<<"$1") endpoint=$(jq -r .private_endpoint_id <<<"$1")

  # The network must refuse us. "No role" would mean that the request got in
  if answer=$(command az keyvault secret list --vault-name "$vault" --output none 2>&1); then
    bad "$vault answered a request from the internet"
  elif grep -qiE 'ForbiddenBy(Connection|Firewall)|Public network access is disabled' <<<"$answer"; then
    ok "$vault refuses the internet"
  else
    bad "$vault was not refused by the network: $(head -c 200 <<<"$answer" | tr '\n' ' ')"
  fi

  state=$(az network private-endpoint show --ids "$endpoint" --output tsv \
    --query 'privateLinkServiceConnections[0].privateLinkServiceConnectionState.status')
  same "$vault has an approved private endpoint" Approved "$state"

  address=$(az network nic show --query 'ipConfigurations[0].privateIPAddress' --output tsv \
    --ids "$(az network private-endpoint show --ids "$endpoint" --query 'networkInterfaces[0].id' --output tsv)")
  record=$(az network private-dns record-set a show --subscription "$platform" --resource-group "$(get .hub_group)" \
    --zone-name "$(get .key_vault_dns_zone)" --name "$vault" --query 'aRecords[0].ipv4Address' --output tsv)
  same "private DNS sends $vault to its private endpoint" "$address" "$record"

  same "$vault writes its access log" 1 "$(logs_of "$id")"
}

logs_of() { # how many destinations with a workspace a resource has
  az rest --method get --url "https://management.azure.com$1/providers/Microsoft.Insights/diagnosticSettings?api-version=2021-05-01-preview" |
    jq '[.value[] | select(.properties.workspaceId != null)] | length'
}

check_network() { # check_network <spoke as JSON> <IDs of networks linked to the DNS zone>
  local group network team hop open
  group=$(jq -r .network_group <<<"$1") network=$(jq -r .network_name <<<"$1") team=$(jq -r .team_group <<<"$1")

  same "$network is connected to the hub" Connected "$(az network vnet peering list --subscription "$workload" \
    --resource-group "$group" --vnet-name "$network" --query '[].peeringState' --output tsv | lines)"

  if grep -qix "$(jq -r .network_id <<<"$1")" <<<"$2"; then
    ok "$network uses the private DNS zone"
  else
    bad "$network is not linked to the private DNS zone"
  fi

  # shellcheck disable=SC2016 # the backquotes belong to the query
  open=$(az network vnet subnet list --subscription "$workload" --resource-group "$group" --vnet-name "$network" --output tsv \
    --query '[?networkSecurityGroup==null || routeTable==null || defaultOutboundAccess!=`false`].name' | lines)
  same "every subnet of $network has rules, routes and no hidden way out" "" "$open"

  hop=$(az network route-table route list --subscription "$workload" --resource-group "$group" --route-table-name "${network/vnet-/rt-}" \
    --query "[?addressPrefix=='0.0.0.0/0'].nextHopType" --output tsv | lines)
  same "$network has no direct way to the internet" "$([ "$(get .firewall_in_use)" = true ] && echo VirtualAppliance || echo None)" "$hop"

  same "no public address in $group and $team" "" "$(for g in "$group" "$team"; do
    az network public-ip list --subscription "$workload" --resource-group "$g" --query '[].name' --output tsv
  done | lines)"
}

# Which of our policies would refuse this resource? Azure answers without creating it
refused_by() { # refused_by <API version> <resource as JSON>
  az rest --method post --body "$(jq -n --arg v "$1" --argjson r "$2" '{resourceDetails: {apiVersion: $v, resourceContent: $r}}')" \
    --url "https://management.azure.com/subscriptions/$workload/providers/Microsoft.PolicyInsights/checkPolicyRestrictions?api-version=2023-03-01" |
    jq -r '.contentEvaluationResult.policyEvaluations[]?
      | select(.evaluationResult == "NonCompliant" and (.effectDetails.policyEffect | ascii_downcase) == "deny")
      | .policyInfo.policyAssignmentId | split("/") | last' | lines || echo "az-failed"
}

check_policies() {
  local here tags elsewhere=brazilsouth group=Microsoft.Resources/subscriptions/resourceGroups
  local policy version resource result tried=""
  here=$(get .location) tags='{"Project":"verify","Environment":"verify"}'
  [ "$here" != "$elsewhere" ] || elsewhere=westeurope

  # policy that must refuse it | API version | resource. The empty one is allowed: rules that refuse everything are broken too
  while IFS='|' read -r policy version resource; do
    # Azure needs about five minutes before it uses a new policy
    for try in $(seq "${POLICY_TRIES:-20}"); do
      result=$(refused_by "$version" "$resource")
      if [ -n "$result" ] || [ -z "$policy" ] || [ "$try" -eq "${POLICY_TRIES:-20}" ]; then break; fi
      sleep "${POLICY_PAUSE:-60}"
    done
    same "${policy:-a correct request is allowed}" "$policy" "$result"
    tried+=$policy$'\n'
  done <<EOF
|2024-03-01|{"type":"$group","name":"verify","location":"$here","tags":$tags}
allowed-group-regions|2024-03-01|{"type":"$group","name":"verify","location":"$elsewhere","tags":$tags}
allowed-regions|2024-05-01|{"type":"Microsoft.Network/virtualNetworks","name":"verify","location":"$elsewhere"}
tag-environment|2024-03-01|{"type":"$group","name":"verify","location":"$here","tags":{"Project":"verify"}}
tag-project|2024-03-01|{"type":"$group","name":"verify","location":"$here","tags":{"Environment":"verify"}}
no-public-ip|2024-05-01|{"type":"Microsoft.Network/networkInterfaces","name":"verify","location":"$here","properties":{"ipConfigurations":[{"name":"main","properties":{"publicIPAddress":{"id":"/subscriptions/$workload/resourceGroups/verify/providers/Microsoft.Network/publicIPAddresses/verify"}}}]}}
no-public-storage|2023-05-01|{"type":"Microsoft.Storage/storageAccounts","name":"verify","location":"$here","properties":{"publicNetworkAccess":"Enabled"}}
no-public-vault|2023-07-01|{"type":"Microsoft.KeyVault/vaults","name":"verify","location":"$here","properties":{"publicNetworkAccess":"Enabled"}}
EOF
  same "every policy was tried" "$(get '.policies[]' | lines)" "$(sed '/^$/d' <<<"$tried" | lines)"
}

roles_at() { # roles_at <principal ID> <scope>: includes what it inherits from above
  az role assignment list --assignee-object-id "$1" --scope "$2" --include-inherited --fill-principal-name false \
    --query "${3:-[].roleDefinitionName}" --output tsv | lines
}

check_access() {
  local subscription plan apply
  plan=$(get .pipeline.plan) apply=$(get .pipeline.apply)
  for subscription in $(printf '%s\n' "$platform" "$workload" | sort -u); do
    same "the plan identity can only read" Reader "$(roles_at "$plan" "/subscriptions/$subscription")"
    same "the apply identity is not Owner" "Contributor,Resource Policy Contributor,Role Based Access Control Administrator" \
      "$(roles_at "$apply" "/subscriptions/$subscription")"
    same "the apply identity is limited in the roles it can assign" "" \
      "$(roles_at "$apply" "/subscriptions/$subscription" "[?roleDefinitionName=='Role Based Access Control Administrator' && condition==null].scope")"
    same "roles in our groups belong to groups and identities, not to people" "" \
      "$(az role assignment list --all --subscription "$subscription" --fill-principal-name false --output tsv \
        --query "[?principalType=='User' && contains(scope, '/resourceGroups/rg-$name-')].scope" | lines)"
    same "the activity log of the subscription is kept" 1 "$(logs_of "/subscriptions/$subscription")"
  done
}

echo "Network, key vault and DNS"
linked=$(az network private-dns link vnet list --subscription "$platform" --resource-group "$(get .hub_group)" \
  --zone-name "$(get .key_vault_dns_zone)" --query "[?virtualNetworkLinkState=='Completed'].virtualNetwork.id" --output tsv)
while read -r spoke; do
  check_vault "$spoke"
  check_network "$spoke" "$linked"
  same "the app identity only reads secrets" "Key Vault Secrets User" \
    "$(roles_at "$(jq -r .app_principal_id <<<"$spoke")" "$(jq -r .key_vault_id <<<"$spoke")")"
done < <(get '.spokes[] | tojson')

echo "Policies"
check_policies
echo "Access and logs"
check_access

if [ "$failed" -gt 0 ]; then
  echo "$failed checks failed." >&2
  exit 1
fi
echo "All checks passed."
