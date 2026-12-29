"""Create the tables and give the shop and the worker their rights. Safe to run again."""
import os
from pathlib import Path

from connections import credential, database, log

ROLES = {"shop": "SHOP_IDENTITY", "worker": "WORKER_IDENTITY"}

if credential:
    # Azure keeps the functions that link a database user to an identity in the "postgres" database
    with database(dbname="postgres") as admin, admin.connection() as connection:
        for role, identity in ROLES.items():
            if not connection.execute("SELECT 1 FROM pg_roles WHERE rolname = %s", (role,)).fetchone():
                connection.execute(
                    "SELECT pgaadauth_create_principal_with_oid(%s, %s, 'service', false, false)",
                    (role, os.environ[identity]),
                )

with database() as db, db.connection() as connection:
    connection.execute(Path("schema.sql").read_text())
log.info("database is ready")
