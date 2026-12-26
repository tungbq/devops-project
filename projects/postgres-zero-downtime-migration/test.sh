#!/usr/bin/env bash
# Moves a live database to a new major version and back while an app keeps writing.
# Fails if one confirmed write is lost or one query fails. Removes everything it created.
set -euo pipefail
cd "$(dirname "$0")"

export COMPOSE_PROJECT_NAME=pg-migration-test POSTGRES_PASSWORD=test-only-admin APP_PASSWORD=test-only-app
dc() { docker compose --profile traffic "$@"; }
trap 'dc down -v --remove-orphans >/dev/null 2>&1' EXIT
step() { printf '\n==> %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
run() { dc exec -T tools sh "/scripts/$1" "${@:2}"; }
served_by() { dc exec -T -e PGPASSWORD="$APP_PASSWORD" tools psql -XqAt -h pooler -p 6432 -U app -d app -c 'SHOW server_version'; }

step "Start the old and new servers, and an app that keeps writing"
dc up -d --build --wait old new pooler tools
dc up -d traffic
sleep 3
echo "the app uses PostgreSQL $(served_by)"

step "A table without a primary key is caught before the move"
dc exec -T tools psql -Xq -h old -d app -c 'CREATE TABLE bad (n int)'
if run 1-check.sh; then fail "the check missed the table"; fi
dc exec -T tools psql -Xq -h old -d app -c 'DROP TABLE bad'

step "Copy while the app writes"
run 2-copy.sh

step "A switch that fails halfway leaves the app where it was"
dc exec -T tools psql -Xq -h new -d app -c 'ALTER SEQUENCE orders_id_seq RENAME TO broken'
if run 3-switch.sh new; then fail "the switch ignored an error"; fi
[[ "$(served_by)" == 14* ]] || fail "the app did not stay on the old server"
dc exec -T tools psql -Xq -h new -d app -c 'ALTER SEQUENCE broken RENAME TO orders_id_seq'

step "Switch the app to the new server"
run 3-switch.sh new
[[ "$(served_by)" == 18* ]] || fail "the app is not on PostgreSQL 18"
sleep 3

step "Switch back, as if the new version caused trouble"
run 3-switch.sh old
[[ "$(served_by)" == 14* ]] || fail "the app is not back on PostgreSQL 14"
sleep 3

step "Switch to the new server for good"
run 3-switch.sh new
sleep 3

step "Stop the app and count its writes"
dc stop -t 30 traffic >/dev/null 2>&1
dc logs --no-log-prefix traffic
[ "$(docker inspect -f '{{.State.ExitCode}}' "$(dc ps -aq traffic)")" = 0 ] || fail "the app lost writes or saw errors"

step "Compare every row on both servers"
sleep 2
run compare.sh

step "Finish"
run 4-finish.sh
