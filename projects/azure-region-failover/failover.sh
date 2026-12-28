#!/usr/bin/env bash
# Makes the database in the other region the one that accepts writes. A person starts it and decides.
#   ./failover.sh planned <a|b>   both regions work, no confirmed write is lost
#   ./failover.sh forced <a|b>    the other region is gone, its last writes may be lost
set -euo pipefail

usage() { sed -n '3,4s/^# *//p' "$0" >&2; exit 2; }
[ $# -eq 2 ] || usage
option=$1 new=$2
case "$new" in a) old=b ;; b) old=a ;; *) usage ;; esac
case "$option" in planned | forced) ;; *) usage ;; esac

# SITE, SERVERS, RESOURCE_GROUPS and FRONT_DOOR. Create it with: terraform output -raw failover_settings
# shellcheck source=/dev/null
source "${SETTINGS:-failover.env}"

stop() { echo "STOPPED: $*" >&2; exit 1; }
server() { # server <a|b> <field>
  az postgres flexible-server show --resource-group "$RESOURCE_GROUPS-$1" --name "$SERVERS-$1" --query "$2" --output tsv
}
app_can_write() { curl -fsS --max-time 15 "$SITE/health" 2>/dev/null | grep -q '"write": true'; }
visitors() { # visitors <a|b> <Enabled|Disabled>: may Front Door send visitors to this region?
  az afd origin update --resource-group "$RESOURCE_GROUPS-global" --profile-name "$FRONT_DOOR" \
    --origin-group-name app --origin-name "region-$1" --enabled-state "$2" --output none
}

[ "$(server "$new" replicationRole)" != Primary ] || stop "$SERVERS-$new already accepts the writes."
old_state=$(server "$old" state || echo unknown)
copying=$(server "$new" replica.replicationState)
echo "$SERVERS-$old (accepts writes now): $old_state"
echo "$SERVERS-$new (copy, to be promoted): replication is $copying"

if [ "$option" = planned ]; then
  if [ "$old_state" != Ready ] || [ "$copying" != Active ]; then
    stop "a planned switch needs both databases. If region $old is really gone, use: $0 forced $new"
  fi
else
  echo "Writes that did not reach region $new yet will be lost. If region $old still works, use planned."
fi

read -r -p "Type $SERVERS-$new to promote it: " answer
[ "$answer" = "$SERVERS-$new" ] || stop "nothing was changed."

if [ "$option" = forced ]; then
  # Two databases that both accept writes would split the data, and nobody could put it together again.
  # One failed check proves little, one successful write proves that the old database lives.
  for _ in $(seq "${CHECKS:-5}"); do
    if app_can_write; then
      stop "the app still writes to region $old. Nothing was changed. Use: $0 planned $new"
    fi
    sleep "${PAUSE:-5}"
  done
fi

echo "Promoting $SERVERS-$new ..."
az postgres flexible-server replica promote --resource-group "$RESOURCE_GROUPS-$new" --name "$SERVERS-$new" \
  --promote-mode switchover --promote-option "$option" --yes --output none

for try in $(seq "${TRIES:-60}"); do
  app_can_write && break
  [ "$try" -lt "${TRIES:-60}" ] || stop "$SERVERS-$new was promoted, but the app cannot write yet. Check the app."
  sleep 1
done
echo "The app writes to region $new."

if [ "$option" = forced ]; then
  # The old region may come back with old data. Nobody should read that.
  visitors "$old" Disabled
  echo "Visitors stay out of region $old until you switch back to it with: $0 planned $old"
else
  visitors "$new" Enabled
fi
