#!/usr/bin/env bash
# Breaks the system in every way we could think of while customers order, then counts.
# Usage: test/run.sh        Needs Docker on x64. Accepts the licences of the emulator and SQL Server Developer.
set -euo pipefail
cd "$(dirname "$0")"
export COMPOSE_FILE="${COMPOSE_FILE:-$PWD/compose.yaml}"
SQL_PASSWORD="Aa1-$(openssl rand -hex 12)"
export SQL_PASSWORD
export COMPOSE_PROGRESS=quiet
tmp=$(mktemp -d)
mkdir "$tmp/accepted"

step() { printf '\n== %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
tool() { docker compose run --rm -T tools python "$@"; }
db() { docker compose exec -T database psql -U postgres -d orders -Atc "$1"; }
break_it() { docker compose kill -s KILL "$1"; }
start() { docker compose start "$1"; }

cleanup() {
  status=$?
  [ "$status" = 0 ] || docker compose logs --tail 10 service-bus shop worker
  docker compose --profile tools down -v --timeout 2
  rm -rf "$tmp"
  exit "$status"
}
trap cleanup EXIT

step "Start the shop, three workers, the invoice system, PostgreSQL and the Service Bus emulator"
docker compose build -q shop
docker compose up -d --wait database
tool setup_database.py
docker compose up -d
for _ in {1..60}; do
  tool -c 'import urllib.request as r; r.urlopen("http://service-bus:5300/health", timeout=3)' 2>/dev/null && ready=1 && break
  [ -z "$(docker compose ps -q --status exited service-bus)" ] || break
  sleep 3
done
[ "${ready:-}" ] || fail "the Service Bus emulator did not start"

step "The shop refuses a wrong order, and a number that belongs to a different order"
tool - >"$tmp/accepted/checked" <<'PYTHON'
import json, urllib.error, urllib.request, uuid

def put(order_id, quantity):
    body = json.dumps({"product": "tea", "quantity": quantity, "country": "DE"}).encode()
    request = urllib.request.Request(f"http://shop:8080/orders/{order_id}", body, {"Content-Type": "application/json"}, method="PUT")
    try:
        return urllib.request.urlopen(request, timeout=5).status
    except urllib.error.HTTPError as error:
        return error.code

first = uuid.uuid4()
answers = [put(first, 1), put(first, 1), put(first, 2), put(uuid.uuid4(), 0)]
assert answers == [202, 202, 409, 400], answers
print(json.dumps({"id": str(first), "product": "tea", "quantity": 1, "country": "DE"}))
PYTHON

step "2000 customers order. The invoice system hangs, then it is off. Workers are killed both times"
tool /test/customers.py 2000 60 >"$tmp/accepted/first" &
customers=$!
sleep 10
docker compose pause invoices
sleep 3
break_it worker
start worker
sleep 12 # longer than the workers wait for an answer
docker compose unpause invoices
sleep 5
break_it invoices
sleep 5
break_it worker
start worker
sleep 10
kill -0 "$customers" || fail "customers were done before the invoice system came back"
start invoices
wait "$customers" || fail "customers noticed that the invoice system was off"

step "200 customers order while the queue is unreachable, then the shop is killed"
shop=$(docker compose ps -q shop)
docker network disconnect busorders_bus "$shop"
cut_off=$(db "SELECT now()")
tool /test/customers.py 200 5 >"$tmp/accepted/second" || fail "customers noticed that the queue was unreachable"
break_it shop
unsent=$(db "SELECT count(*) FROM orders WHERE created_at > '$cut_off' AND done_at IS NULL")
[ "$unsent" = 200 ] || fail "$unsent orders were unsent instead of 200, so this proves nothing"
echo "killed the shop before it could send $unsent saved orders"
docker network connect busorders_bus "$shop"

step "800 customers order while the shop and the workers are killed again and again"
tool /test/customers.py 800 30 --retry >"$tmp/accepted/third" &
customers=$!
for _ in 1 2 3; do
  start shop
  sleep 7
  break_it worker
  break_it shop
  start worker
done
start shop
wait "$customers" || fail "a customer could not order, even after trying again"

step "Copies of 100 finished orders and 20 messages that are not orders arrive"
tool /test/bad-messages.py
tool /test/wait-until-empty.py

step "The dead-letter queue shows what needs a person"
tool dead_letters.py list | tee "$tmp/list"
grep -q 'InvoiceRejected: .*unknown country UK' "$tmp/list" || fail "expected orders with a wrong country"
[ "$(awk '/NotAnOrder/ {n += $1} END {print n}' "$tmp/list")" = 20 ] || fail "expected 20 messages that are not orders"

step "One command corrects the country and sends these orders again"
tool dead_letters.py resend InvoiceRejected --country GB
tool /test/wait-until-empty.py
tool dead_letters.py list

step "Count everything"
again=$(docker compose logs --no-log-prefix worker | grep -c 'delivered again') || fail "no message was delivered twice"
echo "deliveries repeated  $(printf '%6d' "$again")   (a worker was killed while it had the message)"
docker compose logs --no-log-prefix shop | grep 'LATE_ORDERS' >/dev/null || fail "the shop did not report late orders"
cat "$tmp"/accepted/* | tool /test/check.py
echo
echo "PASSED: every accepted order was processed, and its effect was applied once"
