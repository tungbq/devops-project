#!/usr/bin/env bash
# Takes one protection out of the app and expects run.sh to notice. Usage: test/without.sh outbox|idempotency
set -euo pipefail
cd "$(dirname "$0")"

case "${1:-}" in
  outbox) expected="accepted orders were never processed" ;;
  idempotency) expected="sales were counted wrong" ;;
  *) echo "usage: $0 outbox|idempotency" >&2; exit 2 ;;
esac

APP_DIR=$(mktemp -d)
export APP_DIR
trap 'rm -rf "$APP_DIR"' EXIT
cp ../app/* "$APP_DIR"
patch -d "$APP_DIR" -p1 <"without/$1.patch"

if ./run.sh 2>&1 | tee "$APP_DIR/output"; then
  echo "FAILED: the test passed without this protection: $1" >&2
  exit 1
fi
grep -q "FAILED: .*$expected" "$APP_DIR/output" || { echo "FAILED: the test failed for another reason" >&2; exit 1; }
echo
echo "PASSED: the test notices that the $1 is missing"
