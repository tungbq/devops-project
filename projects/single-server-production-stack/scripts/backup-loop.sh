#!/bin/sh
# Backs up on a fixed interval. A failed backup is logged and retried next round.
while true; do
  sh /scripts/backup.sh || echo "backup failed" >&2
  sleep "${BACKUP_INTERVAL_SECONDS:-86400}"
done
