"""Look at the messages that were set aside, and send them again after the cause is fixed.

  python dead_letters.py list
  python dead_letters.py resend InvoiceRejected --country GB
"""
import argparse
import json
import uuid
from collections import Counter

from azure.servicebus import ServiceBusMessage, ServiceBusSubQueue

from connections import QUEUE, database, service_bus


def show(receiver):
    found, position = Counter(), 1
    while messages := receiver.peek_messages(max_message_count=100, sequence_number=position):
        found.update(f"{m.dead_letter_reason}: {m.dead_letter_error_description}" for m in messages)
        position = messages[-1].sequence_number + 1
    for text, count in found.most_common():
        print(f"{count:6}  {text}")
    print(f"{found.total():6}  in total")


def resend(receiver, sender, reason, country):
    seen, sent = set(), 0
    with database() as db:
        while messages := receiver.receive_messages(max_message_count=100, max_wait_time=5):
            if all(m.sequence_number in seen for m in messages):
                break  # only messages with another reason are left
            for message in messages:
                seen.add(message.sequence_number)
                if message.dead_letter_reason != reason:
                    continue
                body = str(message)
                if country:
                    with db.connection() as connection:
                        connection.execute(
                            "UPDATE orders SET country = %s WHERE id = %s", (country, json.loads(body)["order_id"])
                        )
                # With its old ID the queue would silently drop the message as a duplicate
                sender.send_messages(ServiceBusMessage(body, message_id=str(uuid.uuid4())))
                receiver.complete_message(message)
                sent += 1
    print(f"sent {sent} messages again")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("list")
    again = commands.add_parser("resend")
    again.add_argument("reason")
    again.add_argument("--country", help="correct the country of these orders first")
    options = parser.parse_args()

    with service_bus() as bus, bus.get_queue_receiver(QUEUE, sub_queue=ServiceBusSubQueue.DEAD_LETTER) as dead:
        if options.command == "list":
            show(dead)
        else:
            with bus.get_queue_sender(QUEUE) as queue:
                resend(dead, queue, options.reason, options.country)
