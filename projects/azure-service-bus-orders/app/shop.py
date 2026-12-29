"""The shop: saves an order, answers the customer, and hands the order to the queue afterwards."""
import json
import os
import signal
import sys
import threading
import time

import psycopg
from azure.servicebus import ServiceBusMessage
from flask import Flask, request
from waitress import serve

from connections import QUEUE, database, log, service_bus

LATE_AFTER_SECONDS = int(os.environ.get("LATE_AFTER_SECONDS", "900"))

app = Flask(__name__)
db = database(max_size=8)


# The browser picks the order number once. A double click or a retry sends the same number again
@app.put("/orders/<uuid:order_id>")
def accept_order(order_id):
    try:
        body = request.get_json()
        order = (str(body["product"]), int(body["quantity"]), str(body["country"]))
        with db.connection() as connection:  # one transaction: both rows are saved, or none
            new = connection.execute(
                "INSERT INTO orders (id, product, quantity, country) VALUES (%s, %s, %s, %s)"
                " ON CONFLICT (id) DO NOTHING RETURNING id",
                (order_id, *order),
            ).fetchone()
            if new:
                connection.execute("INSERT INTO outbox (order_id) VALUES (%s)", (order_id,))
            elif order != connection.execute(
                "SELECT product, quantity, country FROM orders WHERE id = %s", (order_id,)
            ).fetchone():
                return {"error": "this number belongs to a different order"}, 409
    except (KeyError, TypeError, ValueError, psycopg.DataError, psycopg.IntegrityError):
        return {"error": "send a known product, a quantity from 1 to 1000 and a country"}, 400
    return {"order": str(order_id), "status": "accepted"}, 202


@app.get("/health/live")
def live():
    return {"status": "ok"}


@app.get("/health/ready")
def ready():
    with db.connection() as connection:
        connection.execute("SELECT 1")
    return {"status": "ok"}


def send_saved_orders(sender):
    """Rows leave the outbox only when the queue has confirmed the messages.

    A crash after sending and before the commit sends them again, never zero times.
    """
    with db.connection() as connection:
        rows = connection.execute(
            "DELETE FROM outbox WHERE order_id IN"
            " (SELECT order_id FROM outbox ORDER BY created_at LIMIT 100 FOR UPDATE SKIP LOCKED)"
            " RETURNING order_id"
        ).fetchall()
        if rows:
            sender.send_messages([
                ServiceBusMessage(json.dumps({"order_id": str(order_id)}), message_id=str(order_id))
                for (order_id,) in rows
            ])
    return len(rows)


def publish():
    while True:
        try:
            with service_bus() as bus, bus.get_queue_sender(QUEUE) as sender:
                while True:
                    if not send_saved_orders(sender):
                        time.sleep(0.5)
        except Exception as error:  # the shop keeps selling, whatever happens to the queue
            log.warning("queue not reachable, orders wait in the outbox: %s", str(error)[:200])
            time.sleep(2)


def watch():
    """Write a line that an alert looks for. It covers every reason why an order can get stuck."""
    while True:
        time.sleep(30)
        try:
            with db.connection() as connection:
                (late,) = connection.execute(
                    "SELECT count(*) FROM orders WHERE done_at IS NULL"
                    " AND created_at < now() - make_interval(secs => %s)",
                    (LATE_AFTER_SECONDS,),
                ).fetchone()
            if late:
                log.warning("LATE_ORDERS %d", late)
        except Exception as error:
            log.warning("cannot check for late orders: %s", error)


if __name__ == "__main__":
    for job in (publish, watch):
        threading.Thread(target=job, daemon=True).start()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit())  # Python ignores this signal as the first process of a container
    serve(app, port=8080, threads=8)
