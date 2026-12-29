#!/bin/sh
set -eu
umask 077
printf '"postgres" "%s"\n"app" "%s"\n' "$POSTGRES_PASSWORD" "$APP_PASSWORD" > /etc/pgbouncer/users.txt
route=/etc/pgbouncer/route/databases.ini
# Keep the current route when the container restarts, or a restart would undo the switch
if [ ! -s "$route" ]; then
  printf '[databases]\napp = host=old port=5432 dbname=app\n' > "$route"
  chmod 644 "$route"
fi
exec pgbouncer /etc/pgbouncer/pgbouncer.ini
