#!/usr/bin/env bash
# Asks the query what went wrong in a recording, on Microsoft's own query engine in a container.
# Usage: test/check.sh <folder from record.sh>        Needs Docker on an Intel or AMD machine.
set -euo pipefail
DATA=$(realpath "${1:?Usage: test/check.sh <folder from record.sh>}")
cd "$(dirname "$0")"

# 2026.12.25.1246-ga-cd3b1b1-198358432, pinned by digest
IMAGE=mcr.microsoft.com/azuredataexplorer/kustainer-linux@sha256:666daa275f770c785ad09827eb8f6c2c4fb63a91c7953f36bed1a82a51b10ee2
NAME=tracing-kusto

[[ $(uname -m) == x86_64 ]] || { echo "Microsoft's Kusto emulator needs an Intel or AMD machine" >&2; exit 1; }

trap 'docker rm -f "$NAME" >/dev/null 2>&1' EXIT
for _ in 1 2 3 4; do docker pull -q "$IMAGE" && break; sleep 10; done
docker run -d --name "$NAME" -m 4G -e ACCEPT_EULA=Y -p 127.0.0.1::8080 "$IMAGE" >/dev/null
KUSTO="http://$(docker port "$NAME" 8080/tcp)"

for _ in {1..60}; do
  if curl -sf -o /dev/null -H 'Content-Type: application/json' -d '{"csl":".show cluster"}' "$KUSTO/v1/rest/mgmt"; then
    python3 check.py "$DATA" "$KUSTO"
    exit
  fi
  sleep 2
done
docker logs --tail 50 "$NAME" >&2
echo "FAILED: the query engine did not start" >&2
exit 1
