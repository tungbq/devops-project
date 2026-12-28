"""The worker: takes orders from the queue and has an invoice made for each one.

The queue delivers at least once, so the same order can arrive again. Its effect is applied once.
"""
import http.client
import json
import os
import signal
import threading
import urllib.error
import urllib.request
from uuid import UUID

import psycopg
from azure.servicebus import AutoLockRenewer
from psycopg_pool import PoolTimeout

from connections import QUEUE, database, log, service_bus

INVOICE_URL = os.environ["INVOICE_URL"]
TEMPORARY = (OSError, http.client.HTTPException, psycopg.OperationalError, PoolTimeout)
ONE_DAY = 24 * 60 * 60

stopping = threading.Event()


class Rejected(Exception):
    """Trying again cannot help. The message goes to the dead-letter queue with this reason."""

    def __init__(self, reason, detail):
        super().__init__(detail)
        self.reason = reason


def create_invoice(order_id, product, quantity, country):
    order = {"reference": str(order_id), "product": product, "quantity": quantity, "country": country}
    request = urllib.request.Request(
        INVOICE_URL, json.dumps(order).encode(), {"Content-Type": "application/json"}
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return json.load(response)["number"]
    except urllib.error.HTTPError as error:
        if error.code in (400, 422):  # only these say that the order itself is wrong
            raise Rejected("InvoiceRejected", error.read().decode(errors="replace")[:500]) from error
        raise


def handle(message, db):
    try:
        order_id = UUID(json.loads(str(message))["order_id"])
    except (AttributeError, KeyError, TypeError, ValueError) as error:
        raise Rejected("NotAnOrder", "the message has no order number") from error

    with db.connection() as connection:
        order = connection.execute(
            "SELECT product, quantity, country FROM orders WHERE id = %s", (order_id,)
        ).fetchone()
    if not order:
        raise Rejected("NotAnOrder", "there is no order with this number")

    # A crash after this line repeats the call. The invoice system recognises the order number
    invoice = create_invoice(order_id, *order)

    with db.connection() as connection:  # one transaction
        first_time = connection.execute(
            "UPDATE orders SET invoice = %s, done_at = now() WHERE id = %s AND done_at IS NULL",
            (invoice, order_id),
        ).rowcount
        if first_time:
            connection.execute("UPDATE products SET sold = sold + %s WHERE name = %s", (order[1], order[0]))


def process(receiver, message, db):
    delay = 1
    while True:
        try:
            handle(message, db)
            receiver.complete_message(message)
            return
        except Rejected as error:
            log.warning("set aside as %s: %s", error.reason, error)
            receiver.dead_letter_message(message, reason=error.reason, error_description=str(error))
            return
        except TEMPORARY as error:
            # Keep the message while waiting. Handing it back would use up its deliveries
            # and move good orders to the dead-letter queue during a long outage
            log.warning("waiting %d s, a system is not available: %s", delay, error)
            if stopping.wait(delay):
                receiver.abandon_message(message)
                return
            delay = min(delay * 2, 30)


def work(db):
    with service_bus() as bus, bus.get_queue_receiver(QUEUE) as receiver, AutoLockRenewer() as renewer:
        while not stopping.is_set():
            for message in receiver.receive_messages(max_message_count=1, max_wait_time=5):
                if message.delivery_count:
                    log.info("delivered again, attempt %d", message.delivery_count + 1)
                renewer.register(receiver, message, max_lock_renewal_duration=ONE_DAY)
                process(receiver, message, db)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: stopping.set())
    with database() as pool:
        while not stopping.is_set():
            try:
                work(pool)
            except Exception as error:  # the message comes back when its lock ends
                log.warning("starting again: %s", str(error)[:200])
                stopping.wait(5)
