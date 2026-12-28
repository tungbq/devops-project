"""Plays two servers outside the cluster: Azure's metadata address (a stand-in) and the attacker's own server."""
from http.server import BaseHTTPRequestHandler, HTTPServer


class Outside(BaseHTTPRequestHandler):
    def answer(self, text, status=200):
        self.send_response(status)
        self.end_headers()
        self.wfile.write(text.encode())

    def do_GET(self):
        # Azure also refuses requests without this header
        if self.path.startswith("/metadata/identity/oauth2/token") and self.headers.get("Metadata") == "true":
            self.answer('{"access_token": "stand-in-for-the-node-identity"}\n')
        else:
            self.answer("bad request\n", 400)

    def do_POST(self):
        print("stolen:", self.rfile.read(int(self.headers["Content-Length"])).decode(), flush=True)
        self.answer("thanks for the data\n")


HTTPServer(("", 80), Outside).serve_forever()
