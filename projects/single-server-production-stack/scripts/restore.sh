#!/bin/sh
# Restores a dump over the current database. Usage: restore.sh [file], default: newest.
set -eu
file="${1:-$(ls -1t /backups/app-*.dump | head -n 1)}"
pg_restore --clean --if-exists --single-transaction --dbname="$PGDATABASE" "$file"
echo "restored $file"
