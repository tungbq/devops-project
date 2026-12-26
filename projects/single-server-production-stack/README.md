# Run a web app properly on one server

For a small product that does not need Kubernetes: HTTPS, a private database, and backups that are known to restore.

## The problem

Many small apps run on one server with the database open to the internet, certificates renewed by hand, and backups nobody has ever restored.

## What this delivers

- Automatic HTTPS and security headers through Caddy
- PostgreSQL on an internal network with no route from outside
- App container that is read-only, drops all capabilities and has a memory limit
- Scheduled backups with retention, checked for readability, and a one-command restore
- Health checks, restart policies and log rotation
- Proof in CI: the data is deleted on purpose and must come back from the backup

```mermaid
flowchart LR
  U[Visitor] -- HTTPS --> C[Caddy]
  C --> A[App]
  A --> P[(PostgreSQL, internal network)]
  B[Backup job] --> P
  B --> V[(Backup volume)]
```

## Run it

Needs Docker with Compose.

```bash
./test.sh                       # start, check, lose data, restore, clean up

cp .env.example .env            # then set a password and your domain
docker compose up -d --build
docker compose exec backup sh /scripts/backup.sh      # back up now
docker compose exec backup sh /scripts/restore.sh     # restore the newest
```

For a real domain, point its DNS at the server, open ports 80 and 443, and set `SITE_ADDRESS`.

## Before production

Backups stay on the same server: copy them to object storage in another location. Add host hardening and updates, a firewall, and monitoring that alerts someone.
