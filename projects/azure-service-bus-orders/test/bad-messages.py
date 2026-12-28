"""Put messages into the queue that should not be there: copies of finished orders, and rubbish."""
import json
import uuid

from azure.servicebus import ServiceBusMessage

from connections import QUEUE, database, service_bus

with database() as db, db.connection() as connection:
    finished = connection.execute("SELECT id FROM orders WHERE done_at IS NOT NULL LIMIT 100").fetchall()
assert len(finished) == 100, "need 100 finished orders to copy"

bodies = [json.dumps({"order_id": str(order_id)}) for (order_id,) in finished]
bodies += ["this is not an order"] * 10
bodies += [json.dumps({"order_id": str(uuid.uuid4())}) for _ in range(10)]
with service_bus() as bus, bus.get_queue_sender(QUEUE) as sender:
    # New message IDs, so the duplicate detection of the queue does not help here
    sender.send_messages([ServiceBusMessage(body, message_id=str(uuid.uuid4())) for body in bodies])
