#!/usr/bin/env bash
# Practises the whole plan with real databases while visitors keep reading and ordering
set -euo pipefail
cd "$(dirname "$0")/.."

WORK=$(mktemp -d)
AZ_CALLS=$WORK/az-calls
SETTINGS=$WORK/failover.env
DB_PASSWORD=$(openssl rand -hex 16)
APP_PASSWORD=$(openssl rand -hex 16)
export AZ_CALLS SETTINGS DB_PASSWORD APP_PASSWORD
visitors=

compose() { docker compose -f test/compose.yaml "$@"; }
clean() {
  [ -z "$visitors" ] || kill "$visitors" 2>/dev/null || true
  compose down --volumes --timeout 2 >/dev/null 2>&1
  rm -rf "$WORK"
}
trap clean EXIT

step() { printf '\n== %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
quiet() { "$@" >"$WORK/output" 2>&1 || { cat "$WORK/output" >&2; fail "${*:1:3} ..."; }; } # shows the output only if it fails
sql() { docker exec "failover-db-$1-1" psql -U postgres -d orders -v ON_ERROR_STOP=1 -Atc "$2"; }
orders_in() { sql "$1" "SELECT id FROM orders ORDER BY id"; }
switch() { echo "pg-orders-$2" | PATH="$PWD/test:$PATH" ./failover.sh "$1" "$2" 2>&1 | sed 's/^/   /'; }
wait_for() { # wait_for <seconds> <text> <command>
  local seconds=$1 text=$2
  shift 2
  for _ in $(seq "$seconds"); do "$@" && return; sleep 1; done
  fail "$text"
}
copies() { [ "$(sql "$1" "SELECT count(*) FROM pg_stat_wal_receiver WHERE status = 'streaming'")" = 1 ]; }
visitors_get() { curl -fs --max-time 8 "$SITE/orders" | grep -q "\"region\": \"$1\""; }

start_visitors() { python3 test/visitors.py run "$SITE" "$WORK/log" & visitors=$!; sleep 3; }
# check_visitors <main database> <limits>: every confirmed order is looked up in that database
check_visitors() {
  sleep 3
  kill "$visitors"; wait "$visitors" 2>/dev/null || true
  visitors=
  orders_in "$1" >"$WORK/found"
  python3 test/visitors.py check "$WORK/log" --found "$WORK/found" "${@:2}"
}
# Fills an empty or outdated database from the main one. Azure does this by itself.
copy_from() { # copy_from <main> <copy>
  quiet compose stop "db-$2"
  quiet compose run --rm --no-deps -T -u postgres -e PGPASSWORD="$DB_PASSWORD" "db-$2" sh -c "
    rm -rf \"\$PGDATA\"/* && pg_basebackup -h db-$1 -U postgres -D \"\$PGDATA\" -c fast && touch \"\$PGDATA/standby.signal\""
  quiet compose up -d --wait "db-$2"
  wait_for 30 "region $2 does not copy from region $1" copies "$2"
}

step "Start two regions: A accepts writes, B copies"
quiet docker build -t failover-app:test app
quiet compose up -d --wait --quiet-pull db-a
docker exec -u postgres failover-db-a-1 sh -c "echo 'host replication all all scram-sha-256' >>\"\$PGDATA/pg_hba.conf\""
docker exec -i failover-db-a-1 psql -q -U postgres -d orders -v ON_ERROR_STOP=1 <database/setup.sql
sql a "SELECT pg_reload_conf(); CREATE ROLE app LOGIN PASSWORD '$APP_PASSWORD' IN ROLE orders_app" >/dev/null
copy_from a b
quiet compose up -d --quiet-pull
SITE=http://$(docker port failover-front-1 8080/tcp | head -n 1)
printf 'SITE=%s\nSERVERS=pg-orders\nRESOURCE_GROUPS=rg-orders\nFRONT_DOOR=afd-orders\n' "$SITE" >"$SETTINGS"
wait_for 30 "the site does not answer from region A" visitors_get a

step "1. Region A works. A forced promotion of B must be refused"
start_visitors
: >"$AZ_CALLS"
if switch forced b; then fail "the script promoted B while region A still accepted writes"; fi
if grep -q promote "$AZ_CALLS"; then fail "the promotion was started"; fi
[ "$(sql b 'SELECT pg_is_in_recovery()')" = t ] || fail "B accepts writes, so the data is split"
check_visitors a --max-read-pause 2 --max-write-pause 2 --max-lost-span 0

step "2. Planned switch to B, and home again"
start_visitors
switch planned b
wait_for 60 "A does not copy from B" copies a
check_visitors b --max-read-pause 5 --max-write-pause 30 --max-lost-span 0
start_visitors
switch planned a
wait_for 60 "B does not copy from A" copies b
check_visitors a --max-read-pause 5 --max-write-pause 30 --max-lost-span 0

step "3. Region A is cut off without warning. The link between the regions fails 2 seconds earlier"
start_visitors
docker network disconnect failover_link failover-db-b-1
docker network disconnect failover_link failover-app-b-1
sleep 2
docker network disconnect failover_region-a failover-front-1
if switch planned b; then fail "a planned switch started without region A"; fi
wait_for 20 "nobody can read from region B before the promotion" visitors_get b
[ "$(sql b 'SELECT pg_is_in_recovery()')" = t ] || fail "B was promoted without a decision"
switch forced b
check_visitors b --max-read-pause 15 --max-write-pause 90 --max-lost-span 4
comm -13 "$WORK/found" <(orders_in a) >"$WORK/only-in-a"
[ -s "$WORK/only-in-a" ] || fail "nothing was lost, so this test cannot see lost writes"

step "4. Region A comes back with its old data, becomes a copy of B, and then takes over again"
docker network connect --alias front failover_region-a failover-front-1
docker network connect --alias db-b failover_link failover-db-b-1
docker network connect --alias app-b failover_link failover-app-b-1
sleep 5
[ "$(sql a 'SELECT pg_is_in_recovery()')" = f ] || fail "A should still believe that it is the main database"
visitors_get b || fail "visitors read the old data of region A"
start_visitors
copy_from b a
[ "$(comm -12 "$WORK/only-in-a" <(orders_in b) | wc -l)" = 0 ] || fail "old data of region A came into the new database"
switch planned a
wait_for 20 "visitors are not back in region A" visitors_get a
wait_for 60 "B does not copy from A" copies b
check_visitors a --max-read-pause 5 --max-write-pause 30 --max-lost-span 0
sleep 2
[ "$(orders_in a)" = "$(orders_in b)" ] || fail "the two databases are not the same"

step "All checks passed"
