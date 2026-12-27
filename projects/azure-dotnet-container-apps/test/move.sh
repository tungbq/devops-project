#!/usr/bin/env bash
# Moves a live database between two real SQL Servers while an app keeps reading and writing
set -euo pipefail
# shellcheck source=test/lib.sh
source "$(dirname "$0")/lib.sh"

work=$(mktemp -d)
clean() {
  touch "$work/stop"
  docker rm -f orders-old orders-new >/dev/null 2>&1 || true
  compose down -v >/dev/null 2>&1
  rm -rf "$work"
}
trap clean EXIT

step "Start both database servers"
docker build -q -t orders-app:test app >/dev/null &
docker build -q -t orders-move:test database >/dev/null &
compose up -d --wait --quiet-pull
wait %1 && wait %2
sql old master -Q "CREATE DATABASE Orders"
sql old Orders -i /dev/stdin <database/old-server.sql >/dev/null
sql new master -Q "CREATE DATABASE Orders"

move() { # move <command> [user on the new server]
  docker run --rm --network orders-move_default \
    -e OLD_DB="$(connection old)" -e NEW_DB="$(connection new "${2:-sa}")" orders-move:test "$1"
}
app() { # app <name> <database server> <port>
  docker run -d --name "$1" --network orders-move_default -p "127.0.0.1:$3:8080" \
    -e RELEASE=test -e ConnectionStrings__Orders="$(connection "$2")" orders-app:test >/dev/null
  for _ in $(seq 30); do curl -fs "localhost:$3/health/ready" >/dev/null && return; sleep 1; done
  docker logs "$1" | tail -20
  fail "$1 is not ready"
}
order() { # order <port>, prints the answer and the status code
  curl -s -m 20 -w ' %{http_code}\n' -H 'Content-Type: application/json' \
    -d '{"customerId":3,"productId":2,"quantity":2}' "localhost:$1/orders"
}
app orders-old old 8081

step "The check must refuse a database that depends on another one"
refused() { # refused <words the check must print>
  if move move >"$work/check"; then fail "a blocked move was allowed"; fi
  cut -c1-160 "$work/check"
  grep -q "$1" "$work/check" || fail "the check did not explain the problem"
  if grep -q "Writes paused" "$work/check"; then fail "writes were paused before the problem was found"; fi
}
sql old master -Q "CREATE DATABASE Payroll"
sql old Payroll -Q "CREATE TABLE dbo.Staff (Name nvarchar(100))"
sql old Orders -Q "CREATE VIEW dbo.StaffNames AS SELECT Name FROM Payroll.dbo.Staff"
refused "uses another database: dbo.StaffNames -> Payroll"
sql old Orders -Q "DROP VIEW dbo.StaffNames; EXEC('CREATE VIEW dbo.OtherTables AS SELECT name FROM model.sys.tables')"
refused "SQL71561" # only Microsoft's tool notices this one
sql old Orders -Q "DROP VIEW dbo.OtherTables"

step "A move that fails halfway must give the old database back"
sql new Orders -Q "CREATE LOGIN reader WITH PASSWORD = '$SQL_PASSWORD'; CREATE USER reader; ALTER ROLE db_datareader ADD MEMBER reader"
if move move reader >"$work/failed"; then fail "a move without enough rights succeeded"; fi
grep -q "Writes paused" "$work/failed" || { cat "$work/failed"; fail "the move stopped before it paused writes"; }
tail -n 1 "$work/failed" | cut -c1-150
[[ $(order 8081) == *" 201" ]] || fail "the old database does not accept orders after the failed move"
sql new master -Q "DROP DATABASE Orders; CREATE DATABASE Orders"

step "Move for real, while visitors read and order"
( while [ ! -e "$work/stop" ]; do
    code=$(curl -s -m 20 -o /dev/null -w '%{http_code}' "localhost:8081/orders/$((1000 + RANDOM))")
    echo "$code" >>"$work/reads"; sleep 0.05
  done ) &
( while [ ! -e "$work/stop" ]; do order 8081 >>"$work/orders"; sleep 0.1; done ) &
sleep 3
move move
touch "$work/stop"; wait

reads=$(wc -l <"$work/reads")
bad=$(grep -vc '^200$' "$work/reads" || true)
saved=$(grep -c ' 201$' "$work/orders" || true)
refused=$(grep -c ' 503$' "$work/orders" || true)
other=$(grep -vcE ' (201|503)$' "$work/orders" || true)
echo "Reads during the move: $reads, failed: $bad"
echo "Orders saved: $saved, politely refused during the pause: $refused, other errors: $other"
[ "$bad" -eq 0 ] && [ "$other" -eq 0 ] || { grep -vE ' (201|503)$' "$work/orders" | head -3; sort "$work/reads" | uniq -c; fail "visitors saw errors"; }
[ "$saved" -gt 0 ] && [ "$refused" -gt 0 ] || fail "the test did not order both before and during the pause"

step "Every confirmed order must be in the new database, and new ones must work"
app orders-new new 8082
while read -r id; do
  curl -fs "localhost:8082/orders/$id" >/dev/null || fail "order $id is lost"
done < <(sed -nE 's/^\{"id":([0-9]+)\} 201$/\1/p' "$work/orders")
curl -fs localhost:8082/orders/1003 | tee /dev/null; echo
answer=$(order 8082); echo "First order on the new database: $answer"
[[ $answer == *" 201" ]] || fail "the new database does not accept orders"
[[ $(order 8081) == *" 503" ]] || fail "the old database still accepts orders"

step "The comparison must notice a single changed amount"
sql new Orders -Q "DELETE dbo.Orders WHERE Id = (SELECT MAX(Id) FROM dbo.Orders)" >/dev/null
move compare >/dev/null || { move compare || true; fail "equal databases were reported as different"; }
sql new Orders -Q "UPDATE dbo.Orders SET Total += 0.01 WHERE Id = 1500" >/dev/null
if move compare; then fail "a changed amount was not noticed"; fi

step "All checks passed"
