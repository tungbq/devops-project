"""A very small order app. The same image runs in both regions."""
import json
import os
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg

REGION = os.environ["REGION"]
# The database in this region first, then the one in the other region
READ_HOSTS = os.environ["READ_HOSTS"].split(",")
# One name that always leads to the database that accepts writes
WRITE_HOST = os.environ["WRITE_HOST"]


def access_token():
    """The managed identity's token is the database password. Azure keeps it in a cache."""
    query = urllib.parse.urlencode({
        "resource": "https://ossrdbms-aad.database.windows.net",
        "api-version": "2019-08-01",
        "client_id": os.environ["IDENTITY_CLIENT_ID"],
    })
    request = urllib.request.Request(
        f"{os.environ['IDENTITY_ENDPOINT']}?{query}",
        headers={"X-IDENTITY-HEADER": os.environ["IDENTITY_HEADER"]})
    with urllib.request.urlopen(request, timeout=2) as response:
        return json.load(response)["access_token"]


def connect(host):
    # A new connection each time, and short limits: a database that vanished must not hold visitors up.
    # User, database name and encryption come from the PG* environment variables.
    return psycopg.connect(
        host=host, password=access_token(), connect_timeout=2, options="-c statement_timeout=3000",
        tcp_user_timeout=3000, keepalives_idle=1, keepalives_interval=1, keepalives_count=3)


def connect_for_reading():
    # One by one. psycopg also takes a list of hosts, but it looks up all their names first,
    # and then a healthy region waits for the name of a database in a region that is gone.
    own, other = READ_HOSTS
    try:
        return connect(own)
    except psycopg.OperationalError:
        return connect(other)


def latest_orders():
    with connect_for_reading() as db:
        rows = db.execute("SELECT id, item FROM orders ORDER BY created_at DESC LIMIT 20").fetchall()
    return [{"id": str(row[0]), "item": row[1]} for row in rows]


def save_order(order):
    # The visitor's side chooses the id, so sending the same order twice is safe
    with connect(WRITE_HOST) as db:
        db.execute("INSERT INTO orders (id, item) VALUES (%s, %s) ON CONFLICT (id) DO NOTHING",
                   (order["id"], order["item"]))


def try_write():
    """Really writes an order, then takes it back."""
    with connect(WRITE_HOST) as db:
        db.execute("INSERT INTO orders (id, item) VALUES (gen_random_uuid(), 'health check')")
        db.rollback()


def works(check):
    try:
        check()
        return True
    except (psycopg.Error, OSError):
        return False


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body):
        data = json.dumps({"region": REGION, **body}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            can = {"read": works(latest_orders), "write": works(try_write)}
            # Only reading decides the status. If writing did too, both regions would look broken
            # when the main database is lost, and visitors could not even read.
            self.reply(200 if can["read"] else 503, can)
        elif self.path == "/orders":
            try:
                self.reply(200, {"orders": latest_orders()})
            except (psycopg.Error, OSError):
                self.reply(503, {"error": "orders cannot be read right now"})
        else:
            self.reply(404, {"error": "not found"})

    def do_POST(self):
        if self.path != "/orders":
            return self.reply(404, {"error": "not found"})
        try:
            order = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            save_order(order)
            self.reply(201, {"id": order["id"]})
        except (ValueError, KeyError, TypeError, psycopg.DataError):
            self.reply(400, {"error": "send an id (UUID) and an item"})
        except (psycopg.Error, OSError):
            self.reply(503, {"error": "orders cannot be saved right now"})

    def log_message(self, *args):
        pass  # Front Door and Container Apps already log every request


ThreadingHTTPServer(("", 8080), Handler).serve_forever()
