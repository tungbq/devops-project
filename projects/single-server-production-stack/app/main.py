"""A tiny notes API, enough to show a real app with a database behind the proxy."""

import json
import os
import signal
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg


def connect():
    # Connection settings come from the standard PG* environment variables
    return psycopg.connect(connect_timeout=3)


def init_schema():
    with connect() as db:
        db.execute("CREATE TABLE IF NOT EXISTS notes (id serial PRIMARY KEY, body text NOT NULL)")


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body):
        payload = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        try:
            with connect() as db:
                if self.path == "/healthz":
                    db.execute("SELECT 1")
                    return self.reply(200, {"status": "ok"})
                if self.path == "/notes":
                    rows = db.execute("SELECT id, body FROM notes ORDER BY id").fetchall()
                    return self.reply(200, [{"id": i, "body": b} for i, b in rows])
        except psycopg.Error:
            return self.reply(503, {"error": "database unavailable"})
        return self.reply(404, {"error": "not found"})

    def do_POST(self):
        if self.path != "/notes":
            return self.reply(404, {"error": "not found"})
        length = int(self.headers.get("Content-Length") or 0)
        if not 0 < length <= 4096:
            return self.reply(400, {"error": "body must be 1 to 4096 bytes"})
        text = self.rfile.read(length).decode("utf-8", "replace")
        try:
            with connect() as db:
                row = db.execute("INSERT INTO notes (body) VALUES (%s) RETURNING id", (text,)).fetchone()
        except psycopg.Error:
            return self.reply(503, {"error": "database unavailable"})
        return self.reply(201, {"id": row[0]})


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    init_schema()
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
