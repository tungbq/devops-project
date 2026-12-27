#!/usr/bin/env bash
# Releases an image to Azure Container Apps. Visitors reach it only after it has proved it works.
#   ./release.sh <resource group> <app> <image> <release name>
set -euo pipefail

group=$1 app=$2 image=$3 release=$4
on=(--resource-group "$group" --name "$app")
revision="$app--$release"

# Waits until an address reports this release and can reach the database
works() {
  local url=$1
  for _ in $(seq "${TRIES:-30}"); do
    if [ "$(curl -fsS --max-time 10 "$url/version" 2>/dev/null)" = "$release" ] &&
       curl -fsS --max-time 10 "$url/health/ready" >/dev/null 2>&1; then
      return 0
    fi
    sleep "${PAUSE:-5}"
  done
  return 1
}
show() { az containerapp "$@" --output tsv; }

current=$(show ingress traffic show "${on[@]}" --query "[?weight==\`100\`] | [0].revisionName")
if [ -z "$current" ] || [ "$current" = None ]; then # first release: traffic follows "latest" and names no revision
  current=$(show show "${on[@]}" --query properties.latestReadyRevisionName)
fi

# Pin visitors to the running revision, so the new one starts without any of them
az containerapp ingress traffic set "${on[@]}" --revision-weight "$current=100" --output none
az containerapp update "${on[@]}" --image "$image" --revision-suffix "$release" \
  --set-env-vars "RELEASE=$release" --output none

address=$(show revision show "${on[@]}" --revision "$revision" --query properties.fqdn)
if ! works "${SCHEME:-https}://$address"; then
  az containerapp revision deactivate "${on[@]}" --revision "$revision" --output none
  echo "Release $release does not work. Visitors never saw it and stay on $current." >&2
  exit 1
fi

az containerapp ingress traffic set "${on[@]}" --revision-weight "$revision=100" "$current=0" --output none
public=$(show show "${on[@]}" --query properties.configuration.ingress.fqdn)
if ! works "${SCHEME:-https}://$public"; then
  az containerapp ingress traffic set "${on[@]}" --revision-weight "$current=100" "$revision=0" --output none
  az containerapp revision deactivate "${on[@]}" --revision "$revision" --output none
  echo "Release $release failed on the public address. Visitors are back on $current." >&2
  exit 1
fi

az containerapp revision deactivate "${on[@]}" --revision "$current" --output none
echo "Release $release is live. The one before was $current."
