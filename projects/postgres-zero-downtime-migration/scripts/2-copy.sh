#!/bin/sh
# Copies roles, schema and rows while the app keeps running, then keeps the new server up to date.
. /scripts/lib.sh
/scripts/1-check.sh

echo "roles and schema"
pg_dumpall -h old --roles-only | grep -vE "^(CREATE|ALTER) ROLE $PGUSER( |;)" | sql new >/dev/null
pg_dump -h old -d "$DB" --schema-only | sql new >/dev/null

echo "rows"
sql old -c "CREATE PUBLICATION move FOR ALL TABLES"
sql new -c "CREATE SUBSCRIPTION move CONNECTION '$(conninfo old)' PUBLICATION move" 2>/dev/null
i=0
until [ "$(sql new -c "SELECT count(*) FROM pg_subscription_rel WHERE srsubstate <> 'r'")" = 0 ]; do
  i=$((i + 1)); [ "$i" -lt "${COPY_TIMEOUT:-3600}" ] || fail "the first copy did not finish"
  sleep 1
done
sql new -c "ANALYZE"
echo "copied, and following the old server"
