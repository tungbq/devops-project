"""Plays the visitors: orders and reads all the time, and writes down what was confirmed.

  visitors.py run <site> <log>     until it is stopped
  visitors.py check <log> --found <file with the ids in the database> --max-... <limits>
"""
import argparse
import json
import sys
import threading
import time
import urllib.request
import uuid

EVERY = 0.05  # seconds between two requests


def call(url, body=None):
    request = urllib.request.Request(url, data=body and json.dumps(body).encode())
    try:
        with urllib.request.urlopen(request, timeout=8) as response:
            return json.load(response)["region"]
    except (OSError, ValueError):
        return None


def run(site, log):
    lock = threading.Lock()

    def forever(kind):
        while True:
            order = str(uuid.uuid4()) if kind == "write" else None
            region = call(f"{site}/orders", order and {"id": order, "item": "book"})
            with lock:
                print(json.dumps({"kind": kind, "at": time.time(), "region": region, "id": order}), file=log, flush=True)
            time.sleep(EVERY)

    threading.Thread(target=forever, args=("read",), daemon=True).start()
    forever("write")


def longest_pause(answers):
    """The longest time without a request that worked. The end counts too, or an endless outage would pass."""
    times = [a["at"] for a in answers if a["region"] or a is answers[-1]]
    return max(after - before for before, after in zip(times, times[1:]))


def check(args):
    answers = [json.loads(line) for line in args.log]
    found = set(args.found.read().split())
    reads = [a for a in answers if a["kind"] == "read"]
    writes = [a for a in answers if a["kind"] == "write"]
    confirmed = [a for a in writes if a["region"]]
    lost = [a for a in confirmed if a["id"] not in found]
    lost_span = lost[-1]["at"] - lost[0]["at"] if lost else 0
    no_reads, no_writes = longest_pause(reads), longest_pause(writes)

    print(f"   reading paused {no_reads:.1f} s, writing paused {no_writes:.1f} s, "
          f"{len(lost)} of {len(confirmed)} confirmed writes lost (made within {lost_span:.1f} s)")
    broken = [text for text, wrong in {
        f"reading paused longer than {args.max_read_pause} s": no_reads > args.max_read_pause,
        f"writing paused longer than {args.max_write_pause} s": no_writes > args.max_write_pause,
        f"confirmed writes were lost over more than {args.max_lost_span} s": lost_span > args.max_lost_span,
        "confirmed writes were lost": lost and args.max_lost_span == 0,
        "no write was confirmed": not confirmed,
    }.items() if wrong]
    sys.exit("FAILED: " + ", ".join(broken) if broken else 0)


parser = argparse.ArgumentParser()
commands = parser.add_subparsers(dest="command", required=True)
runner = commands.add_parser("run")
runner.add_argument("site")
runner.add_argument("log", type=argparse.FileType("w"))
checker = commands.add_parser("check")
checker.add_argument("log", type=argparse.FileType("r"))
checker.add_argument("--found", type=argparse.FileType("r"), required=True)
for limit in ("read-pause", "write-pause", "lost-span"):
    checker.add_argument(f"--max-{limit}", type=float, required=True)
arguments = parser.parse_args()
if arguments.command == "run":
    run(arguments.site, arguments.log)
else:
    check(arguments)
