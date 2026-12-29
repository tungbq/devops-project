# Build a small, safe foundation on Azure

The networks, access rules, policies and pipeline that a company needs before its first app moves to Azure, as code, for about 8 US dollars a month.

## The problem

The first app often goes to Azure in a hurry. Everybody is Owner, databases have public addresses, passwords sit in the pipeline, and nobody knows who changed what. Repairing that later, with apps running on it, is slow and risky.

## What this delivers

- A network for every team, connected to a shared one, with no way in from the internet and no way out to it
- Key vaults that can only be reached from inside, and that write down who read what
- Rights for groups, not for people, and a pipeline that is not Owner
- Rules that refuse a wrong region, a missing tag or a public address, for everybody
- One way to change Azure: a reviewed pull request, a plan, an approval, and then exactly that plan
- A check every night that finds changes made by hand
- A script that asks the real Azure whether all of this is true, and one command that removes everything

```mermaid
flowchart LR
  subgraph DevOps[Azure DevOps]
    PR[Pull request<br/>review and checks] --> Plan --> OK{Approval} --> Apply
  end
  subgraph Platform[Platform subscription]
    Hub[Hub network] --- DNS[Private DNS]
    Logs[Log Analytics]
    State[(Terraform state)]
  end
  subgraph Workload[Workload subscription]
    subgraph Spoke[One spoke per team]
      Apps[Subnet for apps] --> PE[Private endpoint] --> KV[Key vault]
    end
  end
  Plan -.->|identity that only reads| Platform
  Apply -->|identity that may change| Platform & Workload
  Hub <-->|peering| Spoke
  KV --> Logs
  Policies[Azure Policy and budget] -.-> Platform & Workload
```

Both subscriptions can be the same one. That is the default, so a trial needs only one.

## Where to find what

| Part | File |
| :-- | :-- |
| Subscriptions and management groups | [management-groups.tf](./bootstrap/management-groups.tf) |
| Resource groups | [main.tf](./terraform/main.tf), [network.tf](./terraform/spoke/network.tf), [vault.tf](./terraform/spoke/vault.tf) |
| Networks, subnets, peering, routes | [hub.tf](./terraform/hub.tf), [network.tf](./terraform/spoke/network.tf) |
| Network rules | [firewall-rules.tf](./terraform/spoke/firewall-rules.tf) |
| Private endpoints and DNS | [vault.tf](./terraform/spoke/vault.tf), [hub.tf](./terraform/hub.tf) |
| Microsoft Entra groups | [identities.tf](./bootstrap/identities.tf) |
| Roles (RBAC) | [access.tf](./terraform/access.tf), [spoke/access.tf](./terraform/spoke/access.tf), [identities.tf](./bootstrap/identities.tf) |
| Managed identities | [spoke/access.tf](./terraform/spoke/access.tf) for apps, [identities.tf](./bootstrap/identities.tf) for the pipeline |
| Key Vault | [vault.tf](./terraform/spoke/vault.tf) |
| Security policies | [policies.tf](./terraform/policies.tf) |
| Logs and budget | [logs.tf](./terraform/logs.tf) |
| Repository and branch protection | [azure-devops.tf](./bootstrap/azure-devops.tf), [branch-policies.tf](./bootstrap/branch-policies.tf) |
| CI/CD pipeline | [azure-pipelines.yml](./azure-pipelines.yml), [run.sh](./pipeline/run.sh) |
| Sign-in without secrets, approval | [deployment-gates.tf](./bootstrap/deployment-gates.tf) |
| Infrastructure as code, remote state | [terraform](./terraform), [state.tf](./bootstrap/state.tf) |
| Automated deployment and drift check | [azure-pipelines.yml](./azure-pipelines.yml), [azure-pipelines-drift.yml](./azure-pipelines-drift.yml) |
| Checks after deployment | [verify.sh](./verify.sh) from outside, [verify-inside.sh](./verify-inside.sh) from inside |
| Documentation | [Decisions and why](./docs/decisions.md), [Runbook](./docs/runbook.md) |

## What it costs

| Part | Price | A month |
| :-- | :-- | --: |
| Private endpoint, one per spoke | 0.01 USD an hour | 7.30 USD |
| Private DNS zone | 0.50 USD a month | 0.50 USD |
| Logs | First 5 GB free, a daily limit stays below that | 0.00 USD |
| State storage, key vault calls, traffic between networks | Cents | under 0.10 USD |
| Networks, network rules, policies, groups, identities, budget | Free | 0.00 USD |
| **Total with one spoke** | | **about 8 USD** |

Every further spoke adds 7.30 USD. Trying it for one day costs about 0.25 USD, or at most 0.75 USD if Azure charges the DNS zone for the full month. Apps come on top.

Prices are for Southeast Asia, from the [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices), read on 29 December 2026. Azure DevOps is free for up to five users.

Left out, because a trial does not need them:

| Service | A month | What is used instead |
| :-- | --: | :-- |
| Azure Firewall | from 288 USD | Spokes have no way to the internet. Set `firewall_private_ip` when they need a controlled one |
| Azure Bastion | from 139 USD | There are no machines to log in to |
| VPN gateway | from 26 USD | Nothing to connect to yet. The hub has room for it |
| NAT gateway | from 33 USD | Nothing may go out |
| DDoS Protection plan | [see price page](https://azure.microsoft.com/en-us/pricing/details/ddos-protection/) | There is no public address to attack |

## Try it without an Azure account

Needs Terraform, `jq` and Bash. Takes about three minutes.

```bash
./test/run.sh
```

It tests the design against a mocked Azure, the pipeline steps and `verify.sh`. Then it makes 39 realistic mistakes, one at a time, such as a public key vault, an Owner role for the pipeline or a removed approval. Each one must be caught by the check that is meant for it.

## Use it on Azure

Needs an Azure subscription where you are Owner, the right to create groups in Microsoft Entra, and an Azure DevOps organization. The [runbook](./docs/runbook.md) has every step.

1. **Prepare.** Copy `bootstrap/terraform.tfvars.example`, fill it in, and run Terraform in `bootstrap` once. It creates the state storage, the identities, the groups and the Azure DevOps project.
2. **Deploy.** Push this folder as a pull request, merge it, read the plan and approve it.
3. **Check.** The pipeline runs `verify.sh`. Run `verify-inside.sh` once yourself.
4. **Remove.** `./remove.sh` deletes everything, after asking.

## Status and limits

This has **not been deployed to a live Azure account** yet. The design is tested with mocked providers, `verify.sh` with a stand-in for the Azure command line, and the pipeline files are checked against Microsoft's schema. That proves what the code asks for, not that Azure accepts all of it.

- Key Vault is the only private service so far. Each other service, such as storage or SQL, needs its own DNS zone and endpoint.
- Teams manage their own resource group. The policies apply there too, but a team could still build a separate network in it, without a connection to the hub.
- The build agents are Microsoft's, so the state storage can be reached from the internet, with a Microsoft Entra sign-in only.
- Sign-in rules (Conditional Access) and on-call alerts are not part of this.
