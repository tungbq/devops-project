"""A small shop with one hole on purpose. Never put it on the internet."""
import subprocess
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

import psycopg


def sql(query, *values):
    with open("/run/secrets/shop/db-password") as file:
        password = file.read().strip()
    with psycopg.connect(host="db", user="shop", password=password, connect_timeout=5) as db:
        return db.execute(query, values).fetchall()


class Shop(BaseHTTPRequestHandler):
    def answer(self, text, status=200):
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.end_headers()
        self.wfile.write(text.encode())

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/healthz":
            self.answer("ok\n")
        elif url.path == "/orders":
            self.answer(f"{sql('SELECT count(*) FROM orders')[0][0]}\n")
        elif url.path == "/parcel":
            number = parse_qs(url.query).get("number", [""])[0]
            # The hole: what the visitor typed becomes part of a shell command
            run = subprocess.run(f"echo Parcel {number} is on its way", shell=True, text=True,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            self.answer(run.stdout)
        else:
            self.answer("not found\n", 404)

    def do_POST(self):
        customer = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        order = sql("INSERT INTO orders (customer) VALUES (%s) RETURNING id", customer)[0][0]
        self.answer(f"order {order}\n", 201)


ThreadingHTTPServer(("", 8080), Shop).serve_forever()
