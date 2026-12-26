#!/bin/sh
# Ends the way back. Run it once the new server has proven itself; the old one can then be removed.
. /scripts/lib.sh
grep -q 'host=new ' /route/databases.ini || fail "the app does not use the new server"
sql old -c "DROP SUBSCRIPTION move" 2>/dev/null
sql new -c "DROP PUBLICATION move"
echo "the new server stands on its own"
