"""Compare what customers were promised with what really happened. Reads the accepted orders from stdin."""
import json
import sys
import urllib.request
from collections import Counter

from connections import database

accepted = {order["id"]: order for order in map(json.loads, sys.stdin)}
with database() as db, db.connection() as connection:
    orders = {str(i): invoice for i, invoice in connection.execute("SELECT id, invoice FROM orders WHERE done_at IS NOT NULL")}
    (saved,) = connection.execute("SELECT count(*) FROM orders").fetchone()
    sold = dict(connection.execute("SELECT name, sold FROM products").fetchall())
with urllib.request.urlopen("http://invoices:8080/") as response:
    system = json.load(response)
invoices = system["invoices"]

expected = Counter()
for order in accepted.values():
    expected[order["product"]] += order["quantity"]

problems = []
if lost := accepted.keys() - orders.keys():
    problems.append(f"{len(lost)} accepted orders were never processed")
if saved != len(accepted):
    problems.append(f"{saved} orders are saved, but {len(accepted)} were accepted")
if invoices != orders:
    problems.append(f"{len(orders)} processed orders do not match the {len(invoices)} invoices")
if sold != expected:
    problems.append(f"sales were counted wrong: {sum(sold.values())} items instead of {expected.total()}")
if not system["repeated"]:
    problems.append("no request was ever repeated, so this run proves nothing about duplicates")

print(f"accepted orders      {len(accepted):6}")
print(f"processed orders     {len(orders):6}")
print(f"invoices             {len(invoices):6}   ({system['repeated']} repeated requests made no second invoice)")
print(f"items sold           {sum(sold.values()):6}   (expected {expected.total()})")
if problems:
    sys.exit("FAILED: " + "\nFAILED: ".join(problems))
