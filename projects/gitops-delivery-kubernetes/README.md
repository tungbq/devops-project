# GitOps delivery on Kubernetes

Every release goes through Git, and the cluster is kept matching it.

## The problem

Deploying by hand with `kubectl` leaves no record of what runs where. Rollbacks are guesswork, and a manual "quick fix" silently drifts from what is in the repository.

## What this delivers

- A pipeline that tests, scans and publishes a container image
- A Helm chart with probes, resource limits, a disruption budget and a locked-down security context
- Argo CD keeping the cluster equal to Git: a release is a pull request, a rollback is a revert
- Proof in CI: each change is deployed to a real cluster, then drift is introduced and must be reverted

```mermaid
flowchart LR
  D[Pull request] --> CI[GitHub Actions: test, build, scan]
  CI --> R[(Container registry)]
  CI --> G[(Git: Helm chart)]
  A[Argo CD] -- watches --> G
  A -- syncs --> K[Kubernetes]
  K -- pulls --> R
  K -. manual change .-> A
```

## Run it

Needs Docker, [kind](https://kind.sigs.k8s.io/), kubectl and Helm.

```bash
./demo.sh          # cluster, image, Argo CD, deploy, drift test
./demo.sh clean    # remove the cluster
```

The demo deploys from the `main` branch on GitHub. To try your own branch: `REPO_URL=<your repo> REVISION=<branch> ./demo.sh`.

## Releasing

Change the code and raise `image.tag` in [`chart/values.yaml`](chart/values.yaml) in the same pull request. After the merge, CI publishes that version once and never overwrites it, and Argo CD rolls it out. Old pods keep serving until the new ones are ready. To roll back, revert the pull request.

## Before production

This is a demonstration, not a production installation. Add an ingress with TLS, pin Argo CD from your own repository, restrict it with a project and single sign-on, and keep secrets in a secrets manager.
