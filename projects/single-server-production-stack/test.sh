#!/usr/bin/env bash
# Starts the stack and proves it: HTTPS, headers, a private database, and a restore after data loss.
# Uses its own project name and ports, and removes everything it created when it finishes.
set -euo pipefail
cd "$(dirname "$0")"

export COMPOSE_PROJECT_NAME=stack-test POSTGRES_PASSWORD=test-only-password
export HTTP_PORT=${HTTP_PORT:-18080} HTTPS_PORT=${HTTPS_PORT:-18443} SITE_ADDRESS=localhost
dc() { docker compose "$@"; }
trap 'dc down -v --remove-orphans >/dev/null 2>&1' EXIT
step() { printf '\n==> %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
# -k: on localhost Caddy signs the certificate with its own local authority
req() { curl -ksS --fail "https://localhost:$HTTPS_PORT$1" "${@:2}"; }

step "Start"
dc up -d --build --wait

step "HTTPS and security headers"
headers=$(req /healthz -D - -o /dev/null)
grep -qi '^strict-transport-security:' <<<"$headers"
grep -qi '^x-content-type-options: nosniff' <<<"$headers"
if grep -qi '^server:' <<<"$headers"; then fail "the Server header is exposed"; fi
echo ok

step "The database is not reachable from outside"
[ -z "$(dc port db 5432 2>/dev/null | grep -v ':0$' || true)" ]
echo ok

step "Write data and back it up"
req /notes -d "survives a restore" >/dev/null
dc exec -T backup sh /scripts/backup.sh

step "Lose the data"
dc exec -T db psql -U app -d app -qc 'DROP TABLE notes'
if req /notes >/dev/null 2>&1; then fail "the API still answers without its table"; fi
echo "table gone, API failing"

step "Restore"
dc exec -T backup sh /scripts/restore.sh
req /notes | grep -q "survives a restore"
echo "data is back"
