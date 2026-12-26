#!/bin/sh
# Finds what would break the move, before anything is changed.
. /scripts/lib.sh
problems=0
problem() { echo "  problem: $*"; problems=$((problems + 1)); }

echo "old: $(sql old -c 'SHOW server_version')   new: $(sql new -c 'SHOW server_version')"
[ "$(sql old -c 'SHOW wal_level')" = logical ] || problem "wal_level on the old server must be logical (needs a restart)"
[ "$(sql new -c 'SHOW wal_level')" = logical ] || problem "wal_level on the new server must be logical, or there is no way back"

for t in $(sql old -c "SELECT format('%I.%I', n.nspname, c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind = 'r' AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND c.relreplident = 'd'
      AND NOT EXISTS (SELECT FROM pg_index i WHERE i.indrelid = c.oid AND i.indisprimary)"); do
  problem "$t has no primary key, so updates and deletes on it would fail"
done
[ "$(sql old -c 'SELECT count(*) FROM pg_largeobject_metadata')" = 0 ] || problem "large objects are not replicated"
[ "$(sql old -c "SELECT count(*) FROM pg_class WHERE relpersistence = 'u' AND relkind = 'r'")" = 0 ] || problem "unlogged tables are not replicated"
for e in $(sql old -c 'SELECT extname FROM pg_extension'); do
  [ "$(sql new -c "SELECT count(*) FROM pg_available_extensions WHERE name = '$e'")" = 1 ] || problem "extension $e is missing on the new server"
done
[ -z "$(sql new -c "$TABLES")" ] || problem "the new database is not empty"

[ "$problems" = 0 ] || fail "$problems problem(s) to fix first"
echo "ready to copy: $(sql old -c "SELECT pg_size_pretty(pg_database_size(current_database()))")"
