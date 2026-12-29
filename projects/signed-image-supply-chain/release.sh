#!/usr/bin/env bash
# The release pipeline: build, scan, push, list the contents, sign.
# Usage: release.sh <folder with a Dockerfile> <image:tag>
# Nothing is pushed if the scan finds a serious vulnerability that has a fix.
set -euo pipefail
source=$1 image=$2
KEYS=${KEYS:?folder with cosign.key}
# Only for the demo: its registry has a private certificate, and another name outside the cluster
PUSH_AS=${PUSH_AS:-$image}
NETWORK=${NETWORK:-host}
CA_FILE=${CA_FILE:-}

COSIGN=ghcr.io/sigstore/cosign/cosign:v3.1.7
SYFT=ghcr.io/anchore/syft:v1.58.0
TRIVY=aquasec/trivy@sha256:62b1e65e8869bc4b4c6aa4fa2b21595256c7c2f6018a9d9ad61caf87187c1969 # 0.74.0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if [ -n "$CA_FILE" ]; then cp "$CA_FILE" "$work/ca.crt"; fi
tool() {
  docker run --rm --network "$NETWORK" -u "$(id -u)" --tmpfs /tmp:mode=1777 -e HOME=/tmp \
    ${CA_FILE:+-e SSL_CERT_FILE=/work/ca.crt} -v "$work:/work" -w /work "$@"
}

echo "build"
docker build -q --provenance=false -t "$PUSH_AS" "$source" >/dev/null

echo "scan"
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache "$TRIVY" image --quiet \
  --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --format template --template \
  '{{ range . }}{{ range .Vulnerabilities }}{{ .VulnerabilityID }} {{ .PkgName }} (fixed in {{ .FixedVersion }}){{ "\n" }}{{ end }}{{ end }}' \
  "$PUSH_AS" || { echo "not released: fix the vulnerabilities above" >&2; exit 1; }

echo "push"
docker push -q "$PUSH_AS" >/dev/null
digest=$(docker inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$PUSH_AS" | grep "^${PUSH_AS%:*}@" | cut -d@ -f2)
# Everything below names the exact content, because a tag can be moved to something else
exact=${image%:*}@$digest

echo "list what is inside (SBOM)"
tool "$SYFT" scan "registry:$exact" -q -o cyclonedx-json=/work/sbom.json

echo "sign the image and its SBOM"
cp "$KEYS/cosign.key" "$work/"
# An empty signing config: our own key, and no entry in the public transparency log
tool "$COSIGN" signing-config create --out signing.json
flags=(--yes --key cosign.key --signing-config signing.json)
tool -e COSIGN_PASSWORD "$COSIGN" sign "${flags[@]}" "$exact" 2>"$work/log" || { cat "$work/log" >&2; exit 1; }
tool -e COSIGN_PASSWORD "$COSIGN" attest "${flags[@]}" --type cyclonedx --predicate sbom.json "$exact" 2>"$work/log" ||
  { cat "$work/log" >&2; exit 1; }
echo "released $exact"
