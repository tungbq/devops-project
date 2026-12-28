# Contain a hacked app on AKS

When someone breaks into one app, they should not get the other apps, the server or your cloud account. This project shows the same break-in before and after protection.

## The problem

Every web app gets a hole one day. The question is how far the attacker gets. On a standard Kubernetes cluster, one hacked app can usually open other teams' databases, borrow the server's cloud identity and send your data anywhere. If the app was also given too many permissions, it can take over the whole server.

## What this delivers

- Network rules that block everything except what the app needs
- App settings that take away admin rights, a writable disk and risky system functions, and that cap memory
- A cluster that refuses containers with dangerous rights, even from an administrator
- An AKS cluster in Terraform: sign-in with Microsoft Entra ID only, a closed Key Vault, automatic security updates
- Proof in CI: twelve attacks must work before protection and must all fail after it, while the shop still sells

```mermaid
flowchart LR
  C[Customers] --> S[Hacked shop]
  S -->|allowed| D[(Its own database)]
  S -.->|blocked| P[(Other team's data)]
  S -.->|blocked| M[Cloud identity]
  S -.->|blocked| I[Internet]
  S -.->|blocked| N[The server]
```

## Before and after

The demo shop has a real hole: text typed on its parcel page is run as a command. All attacks go through that page. Results of the run on 28 December 2026, on a local test cluster:

| Attack from inside the hacked shop | Before | After | Stopped by |
| :-- | :-- | :-- | :-- |
| Read another team's database | Worked | Blocked | Network rules |
| Steal the server's cloud identity (stand-in) | Worked | Blocked | Network rules |
| Download from the internet | Worked | Blocked | Network rules |
| Send customer data to the attacker | Worked | Blocked | Network rules |
| Read the app's Kubernetes token | Worked | Blocked | No token in the app |
| Read all secrets of the shop | Worked | Blocked | No token in the app |
| Take over the server | Worked | Blocked | No token in the app |
| Change the shop's code | Worked | Blocked | No admin rights |
| Save a tool in the container | Worked | Blocked | Read-only disk |
| Listen to network traffic | Worked | Blocked | No special rights |
| Use a risky system function (io_uring) | Worked | Blocked | System call filter |
| Use up the server's memory | Worked | Blocked | Memory limit |
| Read the shop's own orders | Worked | **Still works** | The shop needs them |
| Look up internet names (DNS) | Worked | **Still works** | See the limits below |

One lock can fail, so the demo also tests the next one. A stolen token cannot reach Kubernetes from inside the app and has no permissions elsewhere, and a container with full rights is refused. The other team changed nothing, and its own containers stay unprotected: each namespace needs these rules.

## The order matters

In a real break-in, apply the network rules first, then the other protection, and then kill the old containers instead of waiting for them to stop.

- **Network rules first:** the hacked containers lost the other team's database in less than half a second. When everything was applied at once, they could still reach it for 15 to 31 seconds (three tries each on the local cluster, 28 December 2026).
- **Kill the old containers:** after an update, a replaced container can run on for 30 seconds and still answer visitors. A break-in lives on in it.
- **Check that the rules are active:** Kubernetes accepts a rule before the network enforces it, and a container started in between is not protected yet. The demo asks Cilium, and only then attacks again.

## Try it without an Azure account

Needs Docker, kind, kubectl and Helm. The last line also needs Terraform.

```bash
./demo.sh            # cluster, attacks, protection, same attacks, clean up
KEEP=1 ./demo.sh     # keep the cluster to look around, then: ./demo.sh clean
cd terraform && terraform init -backend=false && terraform test
```

## Use it on Azure

1. Copy `terraform/terraform.tfvars.example` to `terraform.tfvars`, fill it in and run `terraform apply`.
2. Store a password: `az keyvault secret set --vault-name <vault> --name db-password --value "$(openssl rand -hex 16)"`.
3. Replace the words in capitals in [k8s/aks](./k8s/aks) with the Terraform outputs, push your image, and run `kubectl apply -k k8s/aks`.

For your own app, copy [k8s/protected](./k8s/protected) and change the allowed connections. If the app is already running, apply `network-policies.yaml` first. Try it in staging first, because apps often need a path nobody wrote down. Never put the demo shop on the internet.

## Status and limits

The attacks run in CI on a local cluster with Kubernetes 1.36 and Cilium 1.19, the same versions AKS combines. The Terraform is tested with a mocked provider and scanned. None of it has run on a **live Azure account** yet. The cloud identity address is a stand-in that gives out a fake token.

- **Too many permissions are part of the "before".** The shop could edit its own namespace, a common shortcut. Without that, reading secrets and taking over the server would have failed.
- **The attacker keeps what the app can use**, here its own orders. DNS stays open too, and can leak data slowly. Closing it needs Advanced Container Networking Services, an AKS option for 0.025 US dollars per server an hour.
- **This contains an attack, it does not report one.** Defender for Containers adds alerts, for about 7 US dollars per processor core a month (list prices, December 2026).
- AKS Automatic answers DNS on another address. Allow it first, as [Microsoft describes](https://learn.microsoft.com/en-us/azure/aks/azure-cni-powered-by-cilium).
