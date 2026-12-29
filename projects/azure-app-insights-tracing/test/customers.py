"""Orders at a steady pace, and writes down what each customer saw.

Usage: customers.py <name of the period> <orders per second> <seconds> <products, separated by commas>
"""
import json
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

period, rate, seconds, products = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), sys.argv[4].split(",")


def now():
    return datetime.now(timezone.utc).isoformat()


def order(number):
    time.sleep(max(0, begin + number / rate - time.monotonic()))
    content = {"product": products[number % len(products)], "email": f"customer{number}@example.com"}
    request = urllib.request.Request("http://shop:8080/orders", json.dumps(content).encode(), {"Content-Type": "application/json"})
    started = time.monotonic()
    try:
        status = urllib.request.urlopen(request, timeout=30).status
    except urllib.error.HTTPError as error:
        status = error.code
    return {"status": status, "ms": round((time.monotonic() - started) * 1000)}


start, begin = now(), time.monotonic()
with ThreadPoolExecutor(200) as pool:
    orders = list(pool.map(order, range(int(rate * seconds))))
with open("/data/periods.jsonl", "a") as file:
    file.write(json.dumps({"period": period, "start": start, "end": now(), "orders": orders}) + "\n")
failed = sum(o["status"] != 201 for o in orders)
slow = sum(o["status"] == 201 and o["ms"] > 1000 for o in orders)
print(f"{period}: {len(orders)} orders, {failed} failed, {slow} took longer than a second")
