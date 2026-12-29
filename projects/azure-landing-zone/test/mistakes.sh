#!/usr/bin/env bash
# Proves that the tests notice real mistakes. Makes one mistake at a time in a copy of the project,
# and expects the check that is meant for it to fail, with its own message.
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -r . "$work/project"
fail() { echo "FAILED: $*" >&2; exit 1; }

check() { # check <tests> : prints the messages of what failed
  case "$1" in
    pipeline) ./test/pipeline.sh 2>&1 ;;
    *) terraform -chdir="${1%%/*}" test -json -filter="tests/${1##*/}.tftest.hcl" | jq -r 'select(.type == "diagnostic") | .diagnostic.detail' ;;
  esac
}

caught=0
while IFS='|' read -r mistake tests file edit message; do
  [ -n "$mistake" ] || continue
  cp "$file" "$work/original"
  (
    cd "$work/project"
    sed -i -E "$edit" "$file"
    if cmp -s "$file" "$work/original"; then fail "\"$mistake\" changed nothing in $file"; fi
    if check "$tests" >"$work/output"; then fail "\"$mistake\" was not noticed"; fi
    grep -qF "$message" "$work/output" || { cat "$work/output" >&2; fail "\"$mistake\" was not noticed by the check that is meant for it"; }
  )
  cp "$file" "$work/project/$file"
  caught=$((caught + 1))
  echo "caught  $mistake: $message"
done <test/mistakes.txt
echo "$caught mistakes made, each caught by the check that is meant for it."
