#!/bin/sh
# Compares every row of every table on both servers. Run it while nothing writes.
. /scripts/lib.sh
for t in $(sql old -c "$TABLES"); do
  q="SELECT count(*) || ' rows, checksum ' || coalesce(sum(hashtextextended(t::text, 0)), 0) FROM $t t"
  a=$(sql old -c "$q"); b=$(sql new -c "$q")
  [ "$a" = "$b" ] || fail "$t differs: old $a, new $b"
  echo "$t: $a, identical"
done
