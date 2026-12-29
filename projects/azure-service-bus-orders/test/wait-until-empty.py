"""Wait until every saved order has been sent and the queue has no message left, also none that a worker holds."""
import sys
import time

from connections import QUEUE, database, service_bus

give_up = time.monotonic() + 300
with database() as db, service_bus() as bus, bus.get_queue_receiver(QUEUE) as queue:
    while True:
        with db.connection() as connection:
            (unsent,) = connection.execute("SELECT count(*) FROM outbox").fetchone()
        # From the start each time. By itself, peeking goes on after the last message it saw and misses the older ones
        if not unsent and not queue.peek_messages(sequence_number=1):
            break
        if time.monotonic() > give_up:
            sys.exit("FAILED: the queue is not empty after 5 minutes")
        time.sleep(2)
