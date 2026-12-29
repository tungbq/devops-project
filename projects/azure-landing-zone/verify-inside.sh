#!/usr/bin/env bash
# Looks at the landing zone from inside: starts a small machine in each spoke, lets it look up and call the
# key vault and the internet, and deletes it. Takes about 5 minutes and costs about 1 US cent.
#   ./verify-inside.sh expected.json
# Needs the right to create a machine and to use the network (Contributor on the workload subscription).
set -euo pipefail

expected=$(cat "${1:?Usage: ./verify-inside.sh expected.json}")
get() { jq -r "$1" <<<"$expected"; }
workload=$(get .workload) name=$(get .name)
group=rg-$name-inside-check # its own group, so that nothing can stay behind

work=$(mktemp -d)
clean() {
  rm -rf "$work"
  az group delete --subscription "$workload" --name "$group" --yes --no-wait --output none || echo "Delete the group $group yourself." >&2
}

# Nobody can log in: no public address, and the network rules let nothing in. Azure just wants a key
ssh-keygen -q -t ed25519 -N "" -f "$work/key"
az group create --subscription "$workload" --name "$group" --location "$(get .location)" \
  --tags "Project=$name" Environment=check --output none
trap clean EXIT

failed=0
while IFS='|' read -r spoke vault subnet; do
  machine=check-$spoke
  # The machine cannot send its result anywhere, so it writes to its screen, which Azure shows us
  cat >"$work/cloud-init" <<EOF
#cloud-config
write_files:
  - path: /run/look.sh
    content: |
      code() { curl -s -o /dev/null -m 10 -w '%{http_code}' "\$1"; }
      for i in \$(seq 60); do
        address=\$(getent ahostsv4 $vault.vault.azure.net | awk 'NR==1 {print \$1}')
        echo "INSIDE address=\$address vault=\$(code "https://$vault.vault.azure.net/secrets?api-version=7.4") internet=\$(code https://www.microsoft.com) END" >/dev/console
        sleep 10
      done
runcmd:
  - [sh, -c, "bash /run/look.sh &"]
EOF
  echo "$spoke: starting a machine"
  az vm create --subscription "$workload" --resource-group "$group" --name "$machine" --image Ubuntu2404 \
    --size "${VM_SIZE:-Standard_B2ats_v2}" --storage-sku StandardSSD_LRS --subnet "$subnet" --public-ip-address "" --nsg "" \
    --admin-username checker --ssh-key-values "$work/key.pub" --custom-data "$work/cloud-init" --output none
  az vm boot-diagnostics enable --subscription "$workload" --resource-group "$group" --name "$machine" --output none

  result=""
  for _ in $(seq "${TRIES:-30}"); do
    result=$(az vm boot-diagnostics get-boot-log --subscription "$workload" --resource-group "$group" --name "$machine" 2>/dev/null |
      grep -o 'INSIDE address=.* END' | tail -n 1 || true)
    [ -z "$result" ] || break
    sleep "${PAUSE:-10}"
  done
  echo "  the machine says: ${result:-nothing}"

  # 401 is the answer of the vault itself: it was reached, and asks who we are
  if [[ $result =~ address=(10|172|192)\.[0-9.]+\ vault=401\ internet=000 ]]; then
    echo "  ok    $vault has a private address and answers inside, and there is no way to the internet"
  else
    echo "  FAIL  expected a private address, vault=401 and internet=000"
    failed=1
  fi
done < <(get '.spokes | to_entries[] | "\(.key)|\(.value.key_vault_name)|\(.value.workload_subnet_id)"')
[ "$failed" -eq 0 ]
