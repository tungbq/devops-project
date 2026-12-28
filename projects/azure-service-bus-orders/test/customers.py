"""Customers who order. Prints each accepted order, and fails if a customer saw an error.

  customers.py <orders> <seconds> [--retry]    --retry: try again with the same order number
"""
import json
import random
import sys
import time
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor

URL = "http://shop:8080/orders/"
count, seconds = int(sys.argv[1]), float(sys.argv[2])
retry = "--retry" in sys.argv
begin = time.monotonic()


def send(order):
    body = {key: order[key] for key in ("product", "quantity", "country")}
    request = urllib.request.Request(
        URL + order["id"], json.dumps(body).encode(), {"Content-Type": "application/json"}, method="PUT"
    )
    started = time.monotonic()
    with urllib.request.urlopen(request, timeout=5) as response:
        assert response.status == 202, response.status
    return time.monotonic() - started


def customer(number):
    order = {
        "id": str(uuid.uuid4()),
        "product": random.choice(["coffee", "tea", "cups"]),
        "quantity": random.randint(1, 5),
        # The shop accepts "UK", the invoice system only knows "GB"
        "country": "UK" if number % 100 == 0 else random.choice(["DE", "GB", "VN"]),
    }
    time.sleep(max(0, begin + number * seconds / count - time.monotonic()))
    errors = 0
    while True:
        try:
            slowest = send(order)
            if number % 20 == 0:
                slowest = max(slowest, send(order))  # double click
            return order, errors, slowest
        except Exception as error:
            errors += 1
            if not retry or errors > 120:
                return None, f"{errors} errors, last: {error}", 0
            time.sleep(0.5)


with ThreadPoolExecutor(16) as pool:
    results = list(pool.map(customer, range(count)))

accepted = [order for order, _, _ in results if order]
failed = [errors for order, errors, _ in results if not order]
for order in accepted:
    print(json.dumps(order))
saw_errors = sum(1 for order, errors, _ in results if not order or errors)
print(
    f"{len(accepted)} of {count} orders accepted, {saw_errors} customers saw an error,"
    f" slowest answer {max(slowest for _, _, slowest in results) * 1000:.0f} ms",
    file=sys.stderr,
)
if failed:
    sys.exit(f"FAILED: customers could not order. Example: {failed[0]}")
