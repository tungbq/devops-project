"""Stand-in for the invoice system: slow, strict about countries, and one invoice per order number."""
import json
import sqlite3
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FILE = "/tmp/invoices.db"  # survives a restart of the container
COUNTRIES = {"DE", "GB", "VN"}


def run(sql, *values):
    with sqlite3.connect(FILE, timeout=10) as connection:
        return connection.execute(sql, values).fetchall()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        order = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        time.sleep(0.05)
        if order["country"] not in COUNTRIES:
            return self.answer(422, {"error": f"unknown country {order['country']}"})
        run("INSERT INTO requests VALUES (?)", order["reference"])
        run("INSERT OR IGNORE INTO invoices (reference) VALUES (?)", order["reference"])
        ((number,),) = run("SELECT number FROM invoices WHERE reference = ?", order["reference"])
        self.answer(200, {"number": f"INV-{number}"})

    def do_GET(self):
        self.answer(200, {
            "invoices": dict(run("SELECT reference, 'INV-' || number FROM invoices")),
            "repeated": run("SELECT count(*) - count(DISTINCT reference) FROM requests")[0][0],
        })

    def answer(self, status, body):
        self.send_response(status)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())

    def log_message(self, *_):
        pass


run("CREATE TABLE IF NOT EXISTS invoices (number INTEGER PRIMARY KEY, reference TEXT UNIQUE)")
run("CREATE TABLE IF NOT EXISTS requests (reference TEXT)")
ThreadingHTTPServer(("", 8080), Handler).serve_forever()
