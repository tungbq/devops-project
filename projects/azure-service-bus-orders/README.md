# Never lose an order when a system behind the shop is down

Customers can always order, even while the invoice system is off. Every order is processed later, once, and nobody is charged twice.

## The problem

Many shops call the invoice or shipping system while the customer waits. When that system is slow, the customer waits too. When it is down, the customer sees an error and the order is gone. When the shop tries again, the same order may be invoiced twice.

## What this delivers

- The shop saves the order and answers at once. It never calls the invoice system
- A queue (Azure Service Bus) holds the orders until workers have finished them
- Workers start when orders arrive and stop when the queue is empty
- An order that arrives twice is counted once
- An order that can never work is set aside with the reason. One command repairs these orders and sends them again
- An email when a message is set aside, or when an order waits longer than 15 minutes
- No keys and no passwords: each part signs in with its own identity

```mermaid
flowchart LR
  C[Customer] -->|order| S[Shop]
  S -->|save| D[(PostgreSQL)]
  S -->|send later| Q[Queue]
  Q --> W[Workers]
  W --> I[Invoice system]
  W -->|done| D
  Q -->|cannot work| X[Set aside]
```

## How no order gets lost or done twice

**Saving and sending cannot drift apart.** The shop writes the order and a note "still to send" in one database step. The note is deleted only after the queue has confirmed the message. If the shop crashes in between, it finds the note when it starts again. This is called a transactional outbox.

**Delivered at least once, applied once.** A worker can crash after its work and before it tells the queue. The queue then delivers the message again. So the worker marks the order as done and counts the sale in one database step that works only the first time. The order number goes to the invoice system too, which must make one invoice for each number.

## What we broke, what happened

The test sends 3,000 orders and breaks things while customers keep ordering.

| What we broke | What happened |
| :-- | :-- |
| The invoice system hangs, then it is off for 20 seconds | 2,000 orders in that minute, no customer saw an error |
| Workers are killed in the middle of their work | Another worker gets the message within a minute |
| The shop is killed after saving 200 orders and before sending them | All 200 are sent after the restart |
| The shop is killed three more times | Customers who order in these seconds see an error, and trying again works |
| Copies of 100 finished orders arrive | Nothing is counted twice |
| 30 orders have a country the invoice system does not know | Set aside with the reason, repaired and finished with one command |
| 20 messages are not orders at all | Set aside with the reason, the rest goes on |

At the end the test compares every accepted order with the database, the invoices and the sales counter. In the [run on GitHub on 28 December 2026](https://github.com/tungbq/devops-project/actions/runs/52283677332), all 3,001 accepted orders had one invoice each and all 9,058 sold items were counted once.

## Try it without an Azure account

Needs Docker on an Intel or AMD machine, because the Service Bus emulator needs SQL Server, which has no ARM image. Running it accepts the licences of the [emulator](https://github.com/Azure/azure-service-bus-emulator-installer/blob/main/EMULATOR_EULA.txt) and SQL Server Developer.

```bash
./test/run.sh                   # orders, failures, and the count at the end
./test/without.sh outbox        # the same test must fail without the outbox
./test/without.sh idempotency   # and without the "only the first time" rule
cd terraform && terraform init -backend=false && terraform test
```

## Use it on Azure

1. Copy `terraform.tfvars.example` to `terraform.tfvars`, fill it in, and run `terraform apply`. This creates the registry.
2. Build the image from `app` for `linux/amd64`, push it, set `container_image`, and apply again.
3. Create the tables: `az containerapp job start -n job-shop-setup -g rg-shop-staging`.
4. To see what was set aside, start `job-shop-dead-letters` the same way and read its log. To send orders again, start it with [changed arguments](https://learn.microsoft.com/azure/container-apps/jobs#start-a-job-execution-on-demand): `dead_letters.py`, `resend`, `InvoiceRejected`, `--country`, `GB`.

**Which Service Bus tier?** Standard. Basic cannot detect duplicates. Standard has a public address, protected here by identities only, with all keys switched off. Only Premium can be reached through a private address, but it has a fixed price per hour that is much higher. Microsoft lists the [current prices](https://azure.microsoft.com/pricing/details/service-bus/).

**What costs money when nobody orders?** The database, one copy of the shop, the registry and the monthly base fee of Service Bus. Production adds a standby database and a second copy of the shop. Workers cost nothing while the queue is empty.

## Status and limits

The failure test runs in CI against Microsoft's official Service Bus emulator and a real PostgreSQL. The invoice system is a small stand-in. The infrastructure is tested with a mocked provider and scanned. None of it has run on a **live Azure account** yet, so the sign-in with identities, the scaling of the workers and the alerts are not proven by a test.

- The invoice system must accept an order number and make only one invoice for it. If yours cannot, a crash at the wrong moment can still create a second invoice.
- Orders can finish in a different order than they arrived.
- The database is the one part that must be up to accept orders. Production runs a standby in another zone.
- The queue on Azure keeps a message for 14 days, the emulator for one hour at most.
