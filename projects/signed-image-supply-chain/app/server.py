"""The smallest useful app: answers every request, so the demo can show it running."""

from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"released by the pipeline\n")


HTTPServer(("", 8080), Handler).serve_forever()
