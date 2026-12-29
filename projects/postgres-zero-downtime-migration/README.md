# Move a live PostgreSQL database without downtime

For a database that has to change server or major version while the application keeps working.

## The problem

PostgreSQL 14 stopped receiving fixes in November 2026. The usual upgrade, dump and restore, keeps the application offline for as long as the copy takes, and there is no way back once new data has been written.

## What this delivers

- A copy made while the application keeps writing, using PostgreSQL's own logical replication
- A switch where queries wait for less than a second instead of failing
- A way back: replication is turned around during the switch, so returning to the old server loses nothing
- A check that finds what would break the move before anything is changed
- A switch that puts the application back by itself if a step fails before the point of no return
- Proof in CI: an app writes throughout three switches, and every confirmed write must still be there

```mermaid
flowchart LR
  A[App] --> P[PgBouncer]
  P -- before --> O[(PostgreSQL 14)]
  P -. after .-> N[(PostgreSQL 18)]
  O -- replication --> N
  N -. turned around at the switch .-> O
```

## Run it

Needs Docker with Compose.

```bash
./test.sh        # start, copy, switch, go back, switch again, compare every row, clean up
```

One run on a small test database: 11,916 confirmed writes, none lost, none failed. Each switch held traffic for about 0.75 seconds.

The steps for a real move are in [scripts](./scripts/):

| Script | What it does |
| :-- | :-- |
| `1-check.sh` | Finds tables without a primary key, missing extensions and wrong settings |
| `2-copy.sh` | Copies roles, schema and rows, then keeps following |
| `3-switch.sh new` | Moves the application. `3-switch.sh old` brings it back |
| `compare.sh` | Compares every row on both servers, while nothing writes |
| `4-finish.sh` | Ends the way back once the new server has proven itself |

## Before production

- Rehearse on a copy of the real database: the time for the first copy depends on its size.
- The old server needs `wal_level=logical`, which takes one restart, and free disk space for the changes made during the copy.
- Do not change the schema between the copy and the finish, because logical replication does not copy schema changes.
- The scripts use the superuser over the private network. On a managed service, use its replication role and TLS.
- The application must already connect through PgBouncer in transaction mode.
