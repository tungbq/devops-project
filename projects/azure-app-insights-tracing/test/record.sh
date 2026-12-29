#!/usr/bin/env bash
# Starts the shop, causes one incident after the other while customers order, and keeps the telemetry.
# Usage: test/record.sh <empty folder> [period ...]        Needs Docker, but no Azure account.
set -euo pipefail
DATA=$(realpath "${1:?Usage: test/record.sh <empty folder> [period ...]}")
shift
periods=("$@")
[ $# -gt 0 ] || periods=(calm database-locked bad-data payment-slow busy stock-down)
cd "$(dirname "$0")"
UID_GID=$(id -u):$(id -g)
COMPOSE_PROFILES="tools,${COMPOSE_PROFILES:-}"
export DATA UID_GID COMPOSE_PROFILES COMPOSE_PROGRESS=quiet

cleanup() {
  status=$?
  [ "$status" = 0 ] || docker compose logs --tail 15 shop stock
  docker compose down -v --timeout 2
  exit "$status"
}
trap cleanup EXIT

customers() { docker compose exec -T customers python customers.py "$@"; }
sql() { docker compose exec -T database psql -qU postgres -d stock -c "$1"; }
payment_delay() { docker compose exec -T customers python -c "import urllib.request as r; r.urlopen(r.Request('http://payments:8080/delay/$1', method='PUT'))"; }

echo "== Start the shop (Java), the stock service (.NET), PostgreSQL and a stand-in for Azure"
for image in shop stock; do docker compose build -q "$image"; done
docker compose up -d --wait
customers warm-up 4 10 tea,coffee # the first orders are always slow

for period in "${periods[@]}"; do
  sleep 3
  case $period in
    calm) customers calm 3 15 tea,coffee ;;

    database-locked) # a report locks the whole table for three seconds, again and again
      customers "$period" 3 15 tea,coffee &
      for _ in 1 2 3 4; do sql "BEGIN; LOCK TABLE stock; SELECT pg_sleep(3); COMMIT" >/dev/null; sleep 0.3; done
      wait $! ;;

    bad-data) # somebody adds a product and forgets the shelf
      sql "INSERT INTO stock VALUES ('gift-card', 1000, NULL)"
      customers "$period" 3 15 tea,gift-card ;;

    payment-slow)
      payment_delay 3
      customers "$period" 3 15 tea,coffee
      payment_delay 0 ;;

    busy) customers busy 60 20 tea,coffee ;;

    stock-down)
      docker compose stop stock
      customers "$period" 3 15 tea,coffee ;;
  esac
done

sleep 8 # the agents send every few seconds
echo "Recorded $(wc -l <"$DATA/telemetry.jsonl") items"
