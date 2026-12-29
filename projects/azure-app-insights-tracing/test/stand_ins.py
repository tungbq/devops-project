"""Stands in for two addresses outside. Usage: stand_ins.py azure|payments

azure     receives telemetry, like Application Insights, and keeps every item exactly as the agents sent it
payments  the payment provider. PUT /delay/3 makes it answer after 3 seconds
"""
import gzip
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Lock


class StandIn(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def body(self):
        if self.headers.get("Transfer-Encoding") != "chunked":
            return self.rfile.read(int(self.headers.get("Content-Length") or 0))
        data = b""
        while size := int(self.rfile.readline(), 16):
            data += self.rfile.read(size)
            self.rfile.readline()
        self.rfile.readline()
        return data

    def answer(self, status, content, **headers):
        text = json.dumps(content).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(text)))
        for name, value in headers.items():
            self.send_header(name.replace("_", "-"), value)
        self.end_headers()
        self.wfile.write(text)

    def log_message(self, *_):
        pass


class Azure(StandIn):
    lock = Lock()

    def do_POST(self):
        data = self.body()
        if not self.path.endswith("/track"):  # live metrics ask if somebody is watching
            return self.answer(200, {}, x_ms_qps_subscribed="false")
        if self.headers.get("Content-Encoding") == "gzip":
            data = gzip.decompress(data)
        lines = [line for line in data.decode().splitlines() if line]
        with self.lock, open("/data/telemetry.jsonl", "a") as file:
            file.writelines(line + "\n" for line in lines)
        self.answer(200, {"itemsReceived": len(lines), "itemsAccepted": len(lines), "errors": []})


class Payments(StandIn):
    delay = 0.0

    def do_POST(self):
        self.body()
        time.sleep(Payments.delay)
        self.answer(201, {})

    def do_PUT(self):
        Payments.delay = float(self.path.rsplit("/", 1)[1])
        self.answer(200, {})


ThreadingHTTPServer(("", 8080), {"azure": Azure, "payments": Payments}[sys.argv[1]]).serve_forever()
