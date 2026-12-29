# Run only container images your pipeline released

For a team that must be able to show what runs in its cluster and where it came from.

## The problem

By default Kubernetes runs any image. Someone with access to the registry can replace the content behind a tag, and nobody can say what is inside an image or who built it.

## What this delivers

- A release script that builds, scans, pushes, lists the contents (SBOM) and signs
- Nothing is pushed if the scan finds a serious vulnerability that has a fix
- A cluster that refuses images that are unsigned, signed by someone else, missing an SBOM, or from another registry
- Proof in CI: the demo tries eight ways to get another image in, and each must be refused

```mermaid
flowchart LR
  C[Code] --> B[Build] --> S[Scan] --> R[(Registry)]
  R --> G[SBOM and signature] --> R
  R --> K{Kyverno in the cluster}
  K -- signed, with SBOM --> P[Runs]
  K -- anything else --> X[Refused]
```

## Run it

Needs Docker, kind, kubectl, Helm and OpenSSL.

```bash
./demo.sh            # cluster, release, attacks, clean up
KEEP=1 ./demo.sh     # keep the cluster to look around, then: ./demo.sh clean
```

| Attempt | Result |
| :-- | :-- |
| Release an image with known vulnerabilities | Stopped before the push |
| Push without the pipeline | Refused, not signed |
| Sign with another key | Refused, not signed by the release key |
| Sign with the right key, skip the SBOM | Refused, no signed SBOM |
| Replace the content behind a signed tag | Refused, the signature belongs to the old content |
| Use another registry | Refused |
| Hide it in an init container, a debug container or a deployment update | Refused |

To adopt it, copy [release.sh](./release.sh) and [policy.yaml](./policy.yaml), then label a namespace with `images=signed-only`.

## Good to know

Keep Cosign 3's default signature format. With the older format, Kyverno 1.20 accepts the signature but refuses the SBOM when you sign with your own key ([kyverno#17109](https://github.com/kyverno/kyverno/issues/17109)).

## Before production

- Keep the signing key in a cloud key service, or sign without a key using your CI's identity.
- Run several copies of Kyverno. While it is down, nothing new can start in the protected namespaces.
- Start with `validationActions: [Audit]` to see what would be refused.
- Limit who can label namespaces, because the label turns the protection on.
- Scan running images again on a schedule: new vulnerabilities appear after a release.
