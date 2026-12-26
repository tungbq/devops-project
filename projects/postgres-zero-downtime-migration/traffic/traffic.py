"""An app that never stops writing, and remembers every write the database confirmed.

On SIGTERM it stops, then checks that each confirmed write is in the database.
"""

import os
import signal
import sys
import threading
import time

import psycopg

URL = os.environ["DATABASE_URL"]
WORKERS = 4
stop = threading.Event()
confirmed, errors, slowest = [set() for _ in range(WORKERS)], [], [0.0] * WORKERS


def connect():
    # The pooler hands each transaction to any connection, so prepared statements stay off
    return psycopg.connect(URL, prepare_threshold=None, connect_timeout=5)


def work(worker):
    run, n, conn = int(time.time()), 0, None
    while not stop.is_set():
        n += 1
        reference, customer, begun = f"live-{run}-{worker}-{n}", 1 + (n * 7 + worker) % 5000, time.monotonic()
        try:
            conn = conn or connect()
            with conn.transaction():
                conn.execute("INSERT INTO orders (customer_id, reference, amount) VALUES (%s, %s, 5)", (customer, reference))
                conn.execute("UPDATE customers SET balance = balance + 5 WHERE id = %s", (customer,))
            confirmed[worker].add(reference)
        except psycopg.Error as error:
            errors.append(f"{type(error).__name__}: {error}".strip())
            conn = None
            time.sleep(0.2)
        slowest[worker] = max(slowest[worker], time.monotonic() - begun)
        time.sleep(0.005)


signal.signal(signal.SIGTERM, lambda *_: stop.set())
threads = [threading.Thread(target=work, args=(w,)) for w in range(WORKERS)]
for thread in threads:
    thread.start()
stop.wait()
for thread in threads:
    thread.join()

everything = set().union(*confirmed)
with connect() as conn:
    stored = {row[0] for row in conn.execute("SELECT reference FROM orders WHERE reference LIKE 'live-%'")}
    # Each order adds its amount to one balance, so half-applied transactions show up here
    unbalanced = conn.execute(
        "SELECT count(*) FROM customers c JOIN (SELECT customer_id, sum(amount) AS total FROM orders GROUP BY 1) o"
        " ON o.customer_id = c.id WHERE c.balance <> o.total"
    ).fetchone()[0]
lost = everything - stored
print(f"confirmed writes: {len(everything)}, lost: {len(lost)}, failed: {len(errors)}, "
      f"wrong balances: {unbalanced}, slowest write: {max(slowest) * 1000:.0f} ms")
for error in errors[:5]:
    print("  ", error, file=sys.stderr)
sys.exit(bool(lost or errors or unbalanced or not everything))
