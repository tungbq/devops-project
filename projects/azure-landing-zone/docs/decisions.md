# Decisions and why

## Structure

**Two Terraform folders.** `bootstrap` is run by a person, once. It holds everything that gives the pipeline its power: identities, roles, approvals, branch policies. The pipeline runs `terraform` and cannot change `bootstrap`, so a change in the pipeline cannot give itself more rights.

**Management groups are optional.** They are the right place for policies when there are several subscriptions. They also need rights on the whole tenant, which many people do not have in a trial. Without them, the same policies are assigned to each subscription.

**A small number of files instead of a ready-made accelerator.** Microsoft offers complete landing zone modules. They fit a large company. This one can be read in an hour, and shows every choice.

## Network

**No way to the internet from a spoke.** The route `0.0.0.0/0` leads to `None`, the network rules deny it, and Azure's automatic way out is off. Three layers, because each one can be changed by accident. When apps need to go out, put a firewall in the hub and set `firewall_private_ip`. All spokes then go through it.

**Network rules name address ranges, not the tag `VirtualNetwork`.** That tag includes every range in the route table. Ours holds `0.0.0.0/0`, so the tag would have allowed the whole internet. This is easy to miss, so there is a test for it.

**Spokes do not see each other.** Peering is not passed on. Two teams that must talk need a firewall in the hub, where it can be controlled.

**Everything that comes in is denied, also from Azure's load balancer.** A team that adds a load balancer needs one more rule for its health checks.

**One DNS zone per service, in the hub.** If every team made its own `privatelink` zone, names would lead to different places in different networks.

## Access

**Two pipeline identities.** A pull request runs code that nobody has reviewed yet. Its identity can only read. The one that can change Azure opens only from `main`, after an approval. A pull request can still read what Reader can read, so the repository is for people who may see the setup.

**The pipeline is not Owner, but can assign roles.** It has to, because apps and teams get their roles from it. A condition limits it to the roles in `terraform/roles.json`, and to groups and identities. It cannot make anybody Owner, and cannot give a role to a person.

**No stored secrets.** Azure trusts short-lived tokens from two named service connections (workload identity federation). There is nothing to leak or to renew.

**Teams are Contributor in one resource group.** The network is in another group that they can only use through the platform team. Policies apply to both.

## State

**The state storage has a public address.** Microsoft's build agents have no fixed address. Private agents would close this, but cost a machine that runs all the time. So the protection is the sign-in: storage keys are off, and only the pipeline and the platform group have a role. The storage policy has one exception, for this resource group.

**A lock keeps its settings.** The pipeline is Contributor and could switch storage keys on. The lock prevents that, and a Contributor cannot remove it. Writing data still works.

**Each folder has its own container.** The pipeline cannot read the state of `bootstrap`.

## Rules and logs

**Policies refuse, they do not only report.** The built-in policies for storage and Key Vault only report by default, so `Deny` is set explicitly.

**Tags are required on resource groups only.** Azure creates some resources by itself, without tags. A stricter rule would block those.

**Purge protection is off by default.** It stops a deleted vault from being destroyed for good, and it can never be switched off. In a trial it would block the name for days. Set `purge_protection = true` for a real app.

**The log limit drops logs.** Above 0.16 GB a day, new logs are lost until the next day. This keeps a trial free. Raise `daily_log_limit_gb` before anything important runs here.

**Defender for Cloud stays on its free level.** It gives a security score and recommendations. The paid plans, which also detect attacks, are charged per resource, so they are a decision for each app.

**The budget warns, it does not stop anything.** Azure has no hard limit for normal subscriptions.
