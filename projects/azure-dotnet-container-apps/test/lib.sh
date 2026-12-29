#!/usr/bin/env bash
# Shared by the test scripts
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit
SQL_PASSWORD="Aa1-$(openssl rand -hex 12)"
export SQL_PASSWORD

step() { printf '\n== %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
compose() { docker compose -f test/compose.yaml "$@"; }
connection() { echo "Server=$1;Database=Orders;User Id=${2:-sa};Password=$SQL_PASSWORD;Encrypt=True;TrustServerCertificate=True"; }
# sql <server> <database> [sqlcmd options]
sql() {
  compose exec -T "$1" /opt/mssql-tools18/bin/sqlcmd -C -b -I -h -1 -W -f 65001 -U sa -P "$SQL_PASSWORD" -d "$2" "${@:3}"
}
