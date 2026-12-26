# Shared by the migration scripts.
set -eu -o pipefail
DB=${DB:-app}
APP_ROLE=${APP_ROLE:-app}
sql() { h=$1; shift; psql -X -v ON_ERROR_STOP=1 -qAt -h "$h" -d "$DB" "$@"; }
pooler() { psql -X -v ON_ERROR_STOP=1 -qAt -h pooler -p 6432 -d pgbouncer -c "$1"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
# The connection string is stored in the subscription, readable by superusers only
conninfo() { echo "host=$1 dbname=$DB user=$PGUSER password=$PGPASSWORD"; }
TABLES="SELECT format('%I.%I', schemaname, tablename) FROM pg_tables
        WHERE schemaname NOT IN ('pg_catalog', 'information_schema') ORDER BY 1"
