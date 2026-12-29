"""Replays one day of synthetic logs against every rule, on the rule's own schedule.

Usage: check_rules.py <address of the Kusto emulator>
"""
import json
import re
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent
LOGS = PROJECT / "test/logs"
RULES = json.loads((PROJECT / "rules/rules.json").read_text())
TABLES = json.loads((PROJECT / "test/tables.json").read_text())
CASES = json.loads((PROJECT / "test/cases.json").read_text())
DAY = datetime.fromisoformat(CASES["day"])

# The emulator accepts these, Log Analytics or Sentinel does not:
# https://learn.microsoft.com/azure/azure-monitor/logs/log-query-overview#language-differences
# https://learn.microsoft.com/azure/sentinel/scheduled-rules-overview#rule-query
NOT_IN_SENTINEL = re.compile(
    r"\b(cluster|database|cursor_\w+|current_cursor|current_principal\w*|extent_id|extent_tags|python|sql_request)\s*\("
    r"|\bdeclare\s+query_parameters|^\s*alias\s|\b(search|union)\s+\*",
    re.MULTILINE,
)


def fail(message):
    sys.exit(f"FAILED: {message}")


def kusto(kind, text):
    """Send a query or a management command and return the rows as dictionaries."""
    body = json.dumps({"db": "NetDefaultDB", "csl": text}).encode()
    headers = {"Content-Type": "application/json; charset=utf-8", "Accept": "application/json"}
    request = urllib.request.Request(f"{sys.argv[1]}/v1/rest/{kind}", body, headers)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            answer = json.load(response)
    except urllib.error.HTTPError as error:
        fail(f"the engine refused this:\n{text}\n{error.read().decode()}")
    if answer.get("Exceptions"):
        fail(f"the engine stopped halfway: {answer['Exceptions']}")
    table = answer["Tables"][0]
    names = [column["ColumnName"] for column in table["Columns"]]
    return [dict(zip(names, row)) for row in table["Rows"]]


def create_tables():
    for table, columns in TABLES.items():
        schema = ", ".join(f"['{name}']:{kind}" for name, kind in columns.items())
        kusto("mgmt", f".create table {table} ({schema})")


def load(folder):
    for table, columns in TABLES.items():
        rows = [json.loads(line) for line in (LOGS / folder / f"{table}.jsonl").read_text().splitlines()]
        unknown = {name for row in rows for name in row} - set(columns)
        if unknown:
            fail(f"{folder}/{table}.jsonl has columns that are not in tables.json: {unknown}")
        before = kusto("query", f"{table} | count")[0]["Count"]
        kusto("mgmt", f".ingest into table {table} (@'/logs/{folder}/{table}.jsonl') with (format='json')")
        loaded = kusto("query", f"{table} | where isnotnull(TimeGenerated) | count")[0]["Count"] - before
        if loaded != len(rows):
            fail(f"{folder}/{table}.jsonl has {len(rows)} lines, but {loaded} were loaded")


def duration(text):
    days, hours, minutes = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?", text).groups()
    return timedelta(days=int(days or 0), hours=int(hours or 0), minutes=int(minutes or 0))


def clock(now, period):
    """Make now() return this time, and hide logs outside the period, as Sentinel does for every run."""
    return (
        f"set query_now=datetime({now.isoformat()}); set query_datetimescope_column='TimeGenerated'; "
        f"set query_datetimescope_from=datetime({(now - period).isoformat()}); "
        f"set query_datetimescope_to=datetime({now.isoformat()});\n"
    )


def check_clock():
    """Without this, an engine that ignored the clock could make the results below meaningless."""
    now, period = DAY + timedelta(hours=8, minutes=30), timedelta(minutes=15)
    lines = (LOGS / "normal/SigninLogs.jsonl").read_text().splitlines()
    times = [datetime.fromisoformat(json.loads(line)["TimeGenerated"].rstrip("Z")) for line in lines]
    expected = sum(now - period <= time <= now for time in times)
    seen = kusto("query", clock(now, period) + "SigninLogs | summarize All = count(), Recent = countif(TimeGenerated > ago(10m))")[0]
    recent = sum(now - timedelta(minutes=10) < time <= now for time in times)
    if (seen["All"], seen["Recent"]) != (expected, recent) or not 0 < recent < expected < len(times):
        fail(f"the engine ignores the clock: saw {seen}, expected {expected} and {recent}")


def runs(rule):
    """The times at which Sentinel would run the rule on this day."""
    step = duration(RULES[rule]["frequency"])
    return [DAY + step * number for number in range(1, timedelta(days=1) // step + 1)]


def replay(rule, query):
    """Return who was reported during the day, from which address, and when first."""
    alerts = {}
    for now in runs(rule):
        for row in kusto("query", clock(now, duration(RULES[rule]["period"])) + query):
            # Sentinel links the alert to a person or an app through these columns
            person = f"{row['AccountName']}@{row['UPNSuffix']}" if row["AccountName"] else row["AadUserId"]
            if person != row["Account"]:
                fail(f"{rule} names {row['Account']}, but links the alert to {person or 'nobody'}")
            alerts.setdefault((row["Account"], row["IPAddress"]), now)
    return alerts


def names(alerts):
    return ", ".join(f"{account} from {address}" for account, address in alerts) or "nobody"


def main():
    queries = {rule: (PROJECT / f"rules/{rule}.kql").read_text() for rule in RULES}
    if set(CASES["attack"]) != set(RULES) or {path.stem for path in (PROJECT / "rules").glob("*.kql")} != set(RULES):
        fail("every rule needs a .kql file, an entry in rules.json and an attack in cases.json")
    for rule, query in queries.items():
        found = NOT_IN_SENTINEL.search(query)
        if found or len(query) > 10_000:
            fail(f"{rule} does not run in Sentinel: {found.group().strip() if found else 'longer than 10,000 characters'}")
    create_tables()

    print("\n== Normal work only: every rule must stay silent")
    load("normal")
    check_clock()
    for rule, query in queries.items():
        alerts = replay(rule, query)
        if alerts:
            fail(f"{rule} raised a false alarm about {names(alerts)}")
        print(f"ok  {rule}: silent in all {len(runs(rule))} runs of the day")

    print("\n== The same day with a break-in: every rule must name the attacker and nobody else")
    load("attack")
    for rule, query in queries.items():
        attack = CASES["attack"][rule]
        alerts = replay(rule, query)
        if set(alerts) != {(attack["account"], attack["address"])}:
            fail(f"{rule} should report {attack['account']} from {attack['address']}, but reported {names(alerts)}")
        first = next(iter(alerts.values()))
        waited = first - datetime.fromisoformat(f"{CASES['day']}T{attack['at']}")
        print(f"ok  {rule}: {names(alerts)}, by the {first:%H:%M} run, {waited.seconds // 60} minutes after it happened")

    print("\n== Broken rules on purpose: the test must notice every mistake")
    for case in CASES["mistakes"]:
        rule, query = case["rule"], queries[case["rule"]]
        if query.count(case["replace"]) != 1:
            fail(f"cannot break {rule}: '{case['replace']}' must be in the rule exactly once")
        accounts = {account for account, _ in replay(rule, query.replace(case["replace"], case["with"]))}
        attacker = CASES["attack"][rule]["account"]
        noticed = case["blames"] in accounts if "blames" in case else attacker not in accounts
        if not noticed:
            fail(f"nobody would notice that {rule} {case['mistake']}")
        print(f"ok  {rule} {case['mistake']}: " + (f"blames {case['blames']}" if "blames" in case else "misses the attack"))

    print("\nPASSED")


main()
