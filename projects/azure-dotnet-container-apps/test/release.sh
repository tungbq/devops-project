#!/usr/bin/env bash
# Runs release.sh against real containers and a stand-in for the Azure CLI, and checks who gets the visitors
set -euo pipefail
# shellcheck source=test/lib.sh
source "$(dirname "$0")/lib.sh"

AZ_STATE=$(mktemp -d)
APP_DB=$(connection new)
export AZ_STATE APP_DB SCHEME=http TRIES=8 PAUSE=1
clean() {
  docker ps -aq --filter name='^ca-orders--' | xargs -r docker rm -f >/dev/null
  compose down -v >/dev/null 2>&1
  rm -rf "$AZ_STATE"
}
trap clean EXIT

step "Start a database and the first version"
docker build -q -t orders-app:test app >/dev/null
printf 'FROM orders-app:test\nENV ASPNETCORE_HTTP_PORTS=9999\n' | docker build -q -t orders-app:broken - >/dev/null
compose up -d --wait --quiet-pull new
sql new master -Q "CREATE DATABASE Orders"
sql new Orders -i /dev/stdin <database/old-server.sql >/dev/null
docker run -d --name ca-orders--first --network orders-move_default -p 127.0.0.1::8080 \
  -e RELEASE=first -e ConnectionStrings__Orders="$APP_DB" orders-app:test >/dev/null

release() { PATH="$PWD/test:$PATH" ./release.sh rg ca-orders "$1" "$2"; }
visitors_get() { [ "$(cat "$AZ_STATE/traffic")" = "ca-orders--$1" ] || fail "visitors get $(cat "$AZ_STATE/traffic"), not $1"; }
running() { [ "$(docker inspect -f '{{.State.Running}}' "ca-orders--$1")" = "$2" ] || fail "$1 running should be $2"; }

step "A good release gets the visitors, and the old one stops"
release orders-app:test v2
visitors_get v2; running first false

step "A release that does not answer never gets a visitor"
: >"$AZ_STATE/calls"
if release orders-app:broken v3; then fail "a broken release was accepted"; fi
visitors_get v2; running v2 true; running v3 false
if grep -q 'v3=100' "$AZ_STATE/calls"; then fail "visitors were sent to the broken release"; fi

step "A release without its database never gets a visitor"
if APP_DB="${APP_DB/Database=Orders/Database=Missing}" release orders-app:test v4; then fail "a release without a database was accepted"; fi
visitors_get v2; running v4 false

step "If the public address fails, visitors go back"
if BREAK_PUBLIC=1 release orders-app:test v5; then fail "a failing public address was accepted"; fi
visitors_get v2; running v2 true; running v5 false

step "All checks passed"
