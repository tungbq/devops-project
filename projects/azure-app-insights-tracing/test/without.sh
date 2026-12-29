#!/usr/bin/env bash
# Makes one common mistake. The check must fail, with the wrong answer that this mistake leads to. Needs Docker on an Intel or AMD machine.
# Usage: test/without.sh gateway|database|error-handler|java-errors|sampling|privacy
set -euo pipefail
cd "$(dirname "$0")"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R ../shop ../stock "$work"
mkdir "$work/data"
export SHOP_DIR="$work/shop" STOCK_DIR="$work/stock"
change() { # <file> <text to find> <replacement>
  grep -qF -- "$2" "$work/$1" || { echo "FAILED: '$2' is not in $1, so nothing was changed" >&2; exit 1; }
  python3 -c 'import sys; p, a, b = sys.argv[1:]; t = open(p).read(); open(p, "w").write(t.replace(a, b))' "$work/$1" "$2" "$3"
}

case "${1:-}" in
  gateway) # a proxy between the services drops the header "traceparent"
    export STOCK_URL=http://gateway:8080 COMPOSE_PROFILES=gateway
    period=database-locked expected="orders, shop: waits for gateway:8080" ;;
  database) # nobody switched on tracing for PostgreSQL
    change stock/Program.cs ".AddNpgsql()" ""
    period=database-locked expected="orders, stock: its own code" ;;
  error-handler) # the .NET app has no exception handler
    change stock/Program.cs "app.UseExceptionHandler();" ""
    period=bad-data expected="orders, stock: its own code" ;;
  java-errors) # Microsoft's package is used as it comes
    change stock/Program.cs "options.AzureMonitor.EnableTraceBasedLogsSampler = false;" ""
    period=bad-data expected="orders, stock: its own code" ;;
  sampling) # each service decides by itself what it keeps
    change stock/Program.cs ".SetSampler(new ParentBasedSampler(new AlwaysOnSampler()))" ""
    period=busy expected="some of the kept orders have missing steps" ;;
  privacy) # a developer logs the customer's address
    change shop/src/main/java/shop/Shop.java 'log.info("Order {} accepted", number)' 'log.info("Order {} accepted for {}", number, order.email())'
    period=calm expected="the email address of a customer was sent to the logs" ;;
  *) sed -n 3p "$0" >&2; exit 2 ;;
esac

./record.sh "$work/data" "$period"
if ./check.sh "$work/data" 2>&1 | tee "$work/output"; then
  echo "FAILED: nobody would notice this mistake: $1" >&2
  exit 1
fi
grep -qF "$expected" "$work/output" || { echo "FAILED: the check failed for another reason" >&2; exit 1; }
echo
echo "PASSED: the check notices this mistake: $1"
