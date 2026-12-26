#!/bin/sh
# Writes one compressed dump and keeps the newest BACKUP_KEEP files.
set -eu
file="/backups/app-$(date -u +%Y%m%dT%H%M%SZ).dump"
pg_dump --format=custom --file="$file.partial"
# A dump that cannot be listed is not a backup
pg_restore --list "$file.partial" >/dev/null
mv "$file.partial" "$file"
ls -1t /backups/app-*.dump | tail -n +"$((${BACKUP_KEEP:-7} + 1))" | xargs -r rm -f
echo "$file"
