# Move a .NET app from an old server to Azure

A .NET app and its SQL Server database move from one old server to Azure Container Apps and Azure SQL, with every row checked and a way back if something fails.

## The problem

Many business apps still run on one Windows server with IIS and SQL Server next to it. Releases are done by hand, passwords sit in `web.config`, and nobody dares to move the database because nobody can prove that the copy is complete.

## What this delivers

- The app in a small Linux container with no shell, running without admin rights
- A database move that pauses new orders, keeps the pages readable, compares every row, and gives the old database back if anything fails
- A private Azure SQL database with no password at all: the app signs in with its own identity
- Releases that visitors reach only after the new version has proved it works
- One Azure DevOps pipeline: the exact image tested in staging goes to production after approval
- Staging that stops when nobody uses it, and production spread over zones, with restore points, a delete lock and alerts

```mermaid
flowchart LR
  P[Azure DevOps pipeline] --> R[Container registry]
  R --> A[Container Apps]
  U[Users] -->|HTTPS| A
  A -->|identity, private address| D[(Azure SQL)]
  O[(Old SQL Server)] -->|copy and compare| D
```

## What had to change in the app

| On the old server | On Azure |
| :-- | :-- |
| IIS runs the app on Windows | The app serves itself in a Linux container |
| Settings in `web.config` | Environment variables, set by Terraform |
| Database user and password | Managed identity, only the connection string changes |
| "Is it up?" means opening the page | `/health/live` and `/health/ready`, checked by the platform |
| The database is always there | Connecting and reading are retried, because cloud databases restart for maintenance |

## Try it without an Azure account

Needs Docker on an Intel or AMD machine, because Microsoft has no SQL Server image for ARM. Running it accepts the licence of SQL Server Developer.

```bash
./test/move.sh       # moves a live database between SQL Server 2019 and 2025
./test/release.sh    # good and broken releases, and who gets the visitors
cd terraform && terraform init -backend=false && terraform test
```

`move.sh` reads and orders all the time while the database moves. It fails if one read fails or one confirmed order is missing. It also breaks a move on purpose, and changes one amount by 0.01 to prove that the comparison notices.

In the CI run of 27 December 2026, 561 of 561 reads worked, all 50,118 orders matched, and new orders were paused for 36 seconds. A larger database takes longer.

## Do the move

1. **Create the platform.** Copy `terraform.tfvars.example`, then `terraform apply`. Set `database_move_ip` to the address you copy from.
2. **Rehearse.** Restore last night's backup next to the old database and move that copy. This shows how long the pause will be.
3. **Deploy the app.** Push an image, set `container_image`, apply again, run `database/app-access.sql`, and test the app against the rehearsal copy.
4. **Move.** Start again with an empty database (`terraform apply -replace=azurerm_mssql_database.main`), then run the tool on a machine that reaches both sides:
   ```bash
   docker build -t move-database database
   docker run --rm -e OLD_DB -e NEW_DB move-database move
   ```
5. **Let the app in.** Run `database/app-access.sql` again, and check the app on its Azure address.
6. **Switch the domain** to Azure, remove `database_move_ip`, and apply. The database is private from then on.

Until step 6 the way back is simple: make the old database writable again with `ALTER DATABASE Orders SET READ_WRITE`. After that, new orders exist only in Azure.

## Deliver with Azure DevOps

1. Create two service connections with workload identity federation, `orders-staging` and `orders-production`. Neither stores a secret.
2. Let each one push images and manage the app in its own resource group. Production also needs `AcrPull` on the staging registry.
3. Create the environments `orders-staging` and `orders-production`, and add an approval to production.
4. Put your registry names in `azure-pipelines.yml` and create the pipeline from it.

## Status and limits

The database move runs in CI between two real SQL Servers, and `release.sh` runs against real containers with a stand-in for the Azure command line. The infrastructure is tested with a mocked provider and scanned, and the pipeline file is checked against Microsoft's schema. None of it has run on a **live Azure account** yet.

Not covered: files saved on the old server's disk (move them to Blob Storage), Windows sign-in, and SQL Agent jobs (the check reports them). If the rehearsal shows that the pause is too long, use a tool that copies while the old database keeps working, such as Azure Database Migration Service.
