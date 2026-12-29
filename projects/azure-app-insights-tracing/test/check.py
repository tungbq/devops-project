"""Asks the query in queries/ what went wrong in every period, and compares the answer with what customers saw.

Usage: check.py <folder from record.sh> <address of the Kusto emulator>
"""
import json
import re
import sys
import urllib.error
import urllib.request
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

FOLDER, KUSTO = Path(sys.argv[1]), sys.argv[2]
QUERY = (Path(__file__).resolve().parent.parent / "queries/why-orders-fail.kql").read_text()

# What really happened, so what the query must say: which service, and why
CAUSES = {
    "calm": None,
    "database-locked": ("stock", "waits for database"),
    "bad-data": ("stock", "System.InvalidCastException: Column 'shelf' is null."),
    "payment-slow": ("shop", "waits for payments:8080"),
    "stock-down": ("shop", "no good answer from stock:8080"),
}

# The columns of the real tables, as far as the query needs them:
# https://learn.microsoft.com/azure/azure-monitor/reference/tables/apprequests (and appdependencies, appexceptions)
COMMON = {"TimeGenerated": "datetime", "OperationId": "string", "ParentId": "string", "AppRoleName": "string", "ItemCount": "int"}
STEP = {"Id": "string", "Name": "string", "DurationMs": "real", "Success": "bool", "ResultCode": "string"}
TABLES = {
    "AppRequests": COMMON | STEP | {"Url": "string"},
    "AppDependencies": COMMON | STEP | {"Target": "string", "DependencyType": "string", "Data": "string"},
    "AppExceptions": COMMON | {"OuterType": "string", "OuterMessage": "string"},
}


def fail(message):
    sys.exit(f"FAILED: {message}")


def milliseconds(text):
    days, hours, minutes, seconds = re.fullmatch(r"(?:(\d+)\.)?(\d+):(\d+):([\d.]+)", text).groups()
    return ((int(days or 0) * 24 + int(hours)) * 60 + int(minutes)) * 60_000 + float(seconds) * 1000


def to_row(item):
    """What Application Insights does with an item when it arrives: put it into a table."""
    data, tags = item["data"]["baseData"], item["tags"]
    row = {
        "TimeGenerated": item["time"],
        "OperationId": tags.get("ai.operation.id", ""),
        "ParentId": tags.get("ai.operation.parentId", ""),
        "AppRoleName": tags.get("ai.cloud.role", ""),
        "ItemCount": round(100 / (item.get("sampleRate") or 100)),
    }
    match item["data"]["baseType"]:
        case "RequestData" | "RemoteDependencyData" as kind:
            row |= {"Id": data["id"], "Name": data["name"], "DurationMs": milliseconds(data["duration"])}
            row |= {"Success": data["success"], "ResultCode": data.get("responseCode") or data.get("resultCode")}
            if kind == "RequestData":
                return "AppRequests", row | {"Url": data.get("url")}
            return "AppDependencies", row | {"Target": data.get("target"), "DependencyType": data.get("type"), "Data": data.get("data")}
        case "ExceptionData":
            outer = data["exceptions"][0]
            return "AppExceptions", row | {"OuterType": outer["typeName"], "OuterMessage": outer["message"]}
    return None, row


def kusto(kind, text):
    body = json.dumps({"db": "NetDefaultDB", "csl": text}).encode()
    headers = {"Content-Type": "application/json; charset=utf-8", "Accept": "application/json"}
    try:
        with urllib.request.urlopen(urllib.request.Request(f"{KUSTO}/v1/rest/{kind}", body, headers), timeout=60) as response:
            table = json.load(response)["Tables"][0]
    except urllib.error.HTTPError as error:
        fail(f"the engine refused this:\n{text}\n{error.read().decode()}")
    return [dict(zip([column["ColumnName"] for column in table["Columns"]], row)) for row in table["Rows"]]


def ask(period):
    """Run the query as Azure would: it only sees the telemetry of this period."""
    window = f"set query_datetimescope_column='TimeGenerated'; set query_datetimescope_from=datetime({period['start']}); set query_datetimescope_to=datetime({period['end']});\n"
    return kusto("query", window + QUERY)


def load(tables):
    for table, columns in TABLES.items():
        kusto("mgmt", f".create table {table} ({', '.join(f'{name}:{kind}' for name, kind in columns.items())})")
        rows = "\n".join(json.dumps(row) for row in tables[table])
        if rows:
            kusto("mgmt", f".ingest inline into table {table} with (format='json') <|\n{rows}")
        if (loaded := kusto("query", f"{table} | count")[0]["Count"]) != len(tables[table]):
            fail(f"{loaded} of {len(tables[table])} rows were loaded into {table}")


def check_incident(period):
    name, expected = period["period"], CAUSES[period["period"]]
    bad = sum(order["status"] != 201 or order["ms"] > 1000 for order in period["orders"])
    answer = ask(period)
    print(f"\n{name}: customers saw {bad} of {len(period['orders'])} orders fail or take longer than a second")
    for line in answer:
        print(f"  the query says: {line['Orders']} orders, {line['Service']}: {line['Cause']}")
    if expected is None:
        if answer or bad:
            fail(f"{name}: nothing was wrong, so the query must say nothing")
        return
    if not bad:
        fail(f"{name}: no customer noticed anything, so this proves nothing")
    if [(line["Service"], line["Cause"]) for line in answer] != [expected]:
        fail(f"{name}: the query must blame only {expected[0]}: {expected[1]}")
    # An order can take 0.99 seconds in the shop and 1.01 for the customer
    if abs(answer[0]["Orders"] - bad) > 1:
        fail(f"{name}: the query counts {answer[0]['Orders']} orders, but customers saw {bad}")


def check_sampling(period, tables):
    """With many orders the agents keep only some. Those must be complete, and the numbers must still add up."""
    begin, end = datetime.fromisoformat(period["start"]), datetime.fromisoformat(period["end"])
    steps = defaultdict(Counter)
    for table in ("AppRequests", "AppDependencies"):
        for row in tables[table]:
            if begin <= datetime.fromisoformat(row["TimeGenerated"]) <= end:
                steps[row["OperationId"]][row["AppRoleName"], table] += 1
    complete = {("shop", "AppRequests"): 1, ("shop", "AppDependencies"): 2, ("stock", "AppRequests"): 1, ("stock", "AppDependencies"): 1}
    whole = sum(all(found[step] >= number for step, number in complete.items()) for found in steps.values())
    window = f"AppRequests | where TimeGenerated between (datetime({period['start']}) .. datetime({period['end']})) and AppRoleName == 'shop'"
    counted = kusto("query", f"{window} | summarize Kept = count(), Orders = sum(ItemCount)")[0]
    real = len(period["orders"])
    print(f"\nbusy: {real} orders, {counted['Kept']} kept, {whole} of {len(steps)} traces complete, the query counts {counted['Orders']} orders")
    if not 0 < counted["Kept"] < real / 2:
        fail("busy: the agents should keep only some of the orders")
    if whole < len(steps):
        fail("busy: some of the kept orders have missing steps")
    if not real / 2 < counted["Orders"] < real * 1.5:  # an estimate from few traces, but without ItemCount it would be ten times too low
        fail("busy: the number of orders is far from the truth")


def main():
    text = (FOLDER / "telemetry.jsonl").read_text()
    if found := re.search(r"customer\d+@example\.com", text):
        fail(f"the email address of a customer was sent to the logs: {found[0]}")
    tables = defaultdict(list)
    for line in text.splitlines():
        table, row = to_row(json.loads(line))
        if table:
            tables[table].append(row)
    load(tables)
    periods = [json.loads(line) for line in (FOLDER / "periods.jsonl").read_text().splitlines()]
    for period in periods:
        if period["period"] == "busy":
            check_sampling(period, tables)
        elif period["period"] in CAUSES:
            check_incident(period)
    print("\nPASSED")


main()
