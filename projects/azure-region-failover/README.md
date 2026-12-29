# Keep a web app running when an Azure region fails

The app and its database run in two Azure regions. When one region fails, visitors can still read, and one command lets them order again. The whole plan is practised on every change.

## The problem

Many teams have a disaster recovery document that nobody has ever tried. On the bad day, nobody knows how long the recovery takes, how much data is lost, or which step comes first.

## What this delivers

- The same app in two regions. Visitors move to the working one without a DNS change
- A live copy of the database in the second region, so reading goes on before anyone does anything
- One script for the switch. It checks both databases, asks a person, promotes the copy, and waits until the app really writes
- A guard: the script refuses to promote the copy while the old database still accepts writes
- A tested way home, in which old data never overwrites new data
- No database password, no public database address, and Front Door as the only way in to the apps

```mermaid
flowchart LR
  U[Visitors] --> F[Azure Front Door]
  F -->|normally| A[App, region A]
  F -.->|if A fails| B[App, region B]
  A --> DA[(Database A)]
  B --> DB[(Database B)]
  DA -->|live copy| DB
```

## Measured, not promised

| | Reading paused | Writing paused | Confirmed orders lost |
| :-- | --: | --: | --: |
| Planned switch | 1.1 s | 0.9 s | 0 of 90 |
| Region A cut off without warning | 4.1 s | 47.2 s | 29 of 98 |

Run on 28 December 2026 with two "regions" on one small ARM machine, not on Azure. Times on Azure will differ.

The 29 lost orders were all confirmed in the last 2.0 seconds. The test stops the copying 2 seconds before the cut on purpose, because a check that never sees a lost order proves nothing. In repeated runs reading paused for 4 to 8 seconds. Most of the 47 seconds is the script making sure that region A is really gone. The time a person needs to decide comes on top.

## Why a person decides

Front Door moves visitors by itself, because that is safe to undo. Promoting the database is different. If both databases accept orders at the same time, there are two truths, and nobody can put them together again. A broken network can look exactly like a failed region. So the script tries for about half a minute to write through the app. One order that gets through proves that the old database is alive, and the script stops.

The copy is always a little behind. If region A disappears, the orders of the last moments are gone, even if visitors saw "confirmed". An alert tells you when the copy falls more than 5 minutes behind.

## Try it without an Azure account

Needs Docker and Python 3. Takes about 2 minutes after the first download.

```bash
./test/failover.sh
cd terraform && terraform init -backend=false && terraform test
```

While visitors read and order all the time, the test refuses an unsafe promotion, switches to region B and back, cuts region A off, recovers, and goes home. It looks up every confirmed order in the database and fails if a limit is broken.

## Use it on Azure

1. **Create it.** Copy `terraform.tfvars.example` to `terraform.tfvars`, fill it in, and run `terraform apply`. The image must be in a registry that works without region A.
2. **Let Front Door in.** In both Container Apps environments, open Networking and approve the private endpoint request.
3. **Prepare the database.** As a member of the administrator group, from a machine in the network, run `database/setup.sql` in the database `orders`. Then, in the database `postgres`, run this for both names in `terraform output app_identities`:
   ```sql
   SELECT * FROM pgaadauth_create_principal('id-orders-a', false, false); GRANT orders_app TO "id-orders-a";
   ```
4. **Practise.** Do this on a quiet day, and again every few months:
   ```bash
   az extension add --name cdn   # needed for Front Door, better now than on the bad day
   terraform -chdir=terraform output -raw failover_settings > failover.env
   ./failover.sh planned b   # later: planned a
   ```
5. **When region A is really gone**, run `./failover.sh forced b`. When Azure has brought region A back as a copy, go home with `./failover.sh planned a`.

## What it costs, and a cheaper way

You pay for two databases, two copies of the app in each region, private endpoints, traffic between regions, and [Front Door Premium](https://azure.microsoft.com/pricing/details/frontdoor/), the only tier that reaches the apps privately. See also the prices for [PostgreSQL](https://azure.microsoft.com/pricing/details/postgresql/flexible-server/) and [Container Apps](https://azure.microsoft.com/pricing/details/container-apps/).

If the business can wait some hours, keep one region and turn on [geo-redundant backup](https://learn.microsoft.com/azure/postgresql/backup-restore/concepts-business-continuity). You then restore into the paired region when needed. Microsoft gives up to 1 hour of lost data, and the restore time grows with the database.

## Status and limits

The databases, the copying and the promotion in the test are real PostgreSQL 18. A small proxy stands in for Front Door and for the database address that follows the promotion, and [test/az](test/az) stands in for the Azure command line. The infrastructure is tested with a mocked provider and scanned. None of it has run on a **live Azure account** yet.

- Microsoft gives [1 to 3 minutes](https://learn.microsoft.com/azure/postgresql/read-replica/concepts-read-replicas-promote) for a planned promotion. With the settings here, Front Door needs about a minute to notice a failed region.
- After a planned switch, visitors still enter through region A and their orders cross to region B.
- The failure of one data centre inside a region is not covered for the database. Add zone-redundant high availability for that.
