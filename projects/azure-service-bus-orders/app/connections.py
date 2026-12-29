"""Connections to PostgreSQL and Service Bus.

On Azure both accept the app's own identity, so there is no password to store.
"""
import logging
import os

from azure.identity import ManagedIdentityCredential
from azure.servicebus import ServiceBusClient
from psycopg_pool import ConnectionPool

QUEUE = "orders"

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
for noisy in ("azure", "waitress.queue"):
    logging.getLogger(noisy).setLevel(logging.ERROR)
log = logging.getLogger("orders")

client_id = os.environ.get("AZURE_CLIENT_ID")
credential = ManagedIdentityCredential(client_id=client_id) if client_id else None


def database(max_size=1, **options):
    def sign_in():  # called for each new connection, because a token is short-lived
        if credential:
            options["password"] = credential.get_token("https://ossrdbms-aad.database.windows.net/.default").token
        return options

    return ConnectionPool(
        os.environ["DATABASE_URL"],
        kwargs=sign_in,
        min_size=1,
        max_size=max_size,
        timeout=5,
        check=ConnectionPool.check_connection,
        open=True,
    )


def service_bus():
    timeout = {"try_timeout": 20}  # without it, sending can wait for ever on a connection that was cut
    if credential:
        return ServiceBusClient(os.environ["SERVICE_BUS_NAMESPACE"], credential, **timeout)
    return ServiceBusClient.from_connection_string(os.environ["SERVICE_BUS_CONNECTION"], **timeout)
