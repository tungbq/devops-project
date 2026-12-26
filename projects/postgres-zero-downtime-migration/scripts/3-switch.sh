#!/bin/sh
# Sends the app to the other server. Usage: 3-switch.sh new | old
# App queries wait during the switch instead of failing. Replication is then turned around, so the server
# the app just left stays up to date and switching back loses nothing.
. /scripts/lib.sh
to=${1:-}
case $to in new) from=old ;; old) from=new ;; *) fail "usage: 3-switch.sh new | old" ;; esac
[ "$(sql "$to" -c "SELECT count(*) FROM pg_subscription WHERE subname = 'move'")" = 1 ] || fail "$to is not following $from"

send_app_to() { printf '[databases]\n%s = host=%s port=5432 dbname=%s\n' "$DB" "$1" "$DB" > /route/databases.ini; pooler RELOAD; }
# Hundredths of a second since boot
now() { cut -d' ' -f1 /proc/uptime | tr -d .; }
behind() { sql "$from" -c "SELECT pg_wal_lsn_diff('$1', confirmed_flush_lsn) > 0 FROM pg_replication_slots WHERE slot_name = 'move'"; }

# Do not hold traffic for a server that is far behind
i=0
until [ "$(behind "$(sql "$from" -c 'SELECT pg_current_wal_lsn()')")" = f ]; do
  i=$((i + 1)); [ "$i" -lt 150 ] || fail "$to is still behind $from, nothing was changed"
  sleep 0.2
done

# Until replication is turned around, any failure returns the app to the server it came from
back_out() {
  trap - EXIT
  echo "backing out: the app stays on $from" >&2
  sql "$from" -c "ALTER ROLE $APP_ROLE LOGIN" || true
  pooler "RESUME $DB" || true
  exit 1
}
trap back_out EXIT
start=$(now)
pooler "PAUSE $DB"
# Anything that bypasses the pooler must not write to the server being left
sql "$from" -c "ALTER ROLE $APP_ROLE NOLOGIN"
sql "$from" -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename = '$APP_ROLE'" >/dev/null

last=$(sql "$from" -c 'SELECT pg_current_wal_lsn()')
i=0
until [ "$(behind "$last")" = f ]; do
  i=$((i + 1)); [ "$i" -lt 100 ] || fail "the last changes did not arrive in time"
  sleep 0.1
done

# Sequences are not replicated: without this, new rows would reuse existing ids
sql "$from" -c "SELECT format('SELECT setval(%L, %s, %L);', format('%I.%I', schemaname, sequencename), coalesce(last_value, start_value), last_value IS NOT NULL)
  FROM pg_sequences" | sql "$to" >/dev/null

# Turn replication around before the first new write, so nothing is missed
trap 'echo "traffic is still on hold: fix the error above, then finish the steps by hand" >&2' EXIT
sql "$to" -c "DROP SUBSCRIPTION move" 2>/dev/null
sql "$from" -c "DROP PUBLICATION move"
sql "$to" -c "CREATE PUBLICATION move FOR ALL TABLES"
sql "$from" -c "CREATE SUBSCRIPTION move CONNECTION '$(conninfo "$to")' PUBLICATION move WITH (copy_data = false)" 2>/dev/null

sql "$to" -c "ALTER ROLE $APP_ROLE LOGIN"
send_app_to "$to"
pooler "RESUME $DB"
trap - EXIT
echo "the app now uses $to, traffic was held for $((($(now) - start) * 10)) ms"
