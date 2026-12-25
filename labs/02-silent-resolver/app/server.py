#!/usr/bin/env python3
"""checkout-api: a stand-in service that reaches its backend by name.

Standard library only, so the image needs nothing installed.

  GET /healthz   liveness. 200 whenever this process is running.
  GET /readyz    readiness. 200 only if the backend answers right now.
  GET /          the work: call the backend and report exactly what happened,
                 including the name it used and the address that name resolved to.

Every request is also logged as one JSON line on stdout, which is what
`kubectl logs` shows you.
"""
import json
import os
import socket
import sys
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UPSTREAM_HOST = os.environ.get("UPSTREAM_HOST", "cart-api")
UPSTREAM_PORT = int(os.environ.get("UPSTREAM_PORT", "8080"))
UPSTREAM_TIMEOUT = float(os.environ.get("UPSTREAM_TIMEOUT", "2"))


def resolve(host):
    """Return (address, None) or (None, reason)."""
    try:
        return socket.gethostbyname(host), None
    except OSError as exc:
        return None, "%s: %s" % (type(exc).__name__, exc)


def call_upstream():
    """Return (http_status, report). The report says which stage failed."""
    started = time.monotonic()
    address, resolve_error = resolve(UPSTREAM_HOST)
    if resolve_error:
        return 502, {
            "upstream": "error",
            "upstream_host": UPSTREAM_HOST,
            "stage": "resolve",
            "error": resolve_error,
        }
    url = "http://%s:%d/healthz" % (address, UPSTREAM_PORT)
    try:
        with urllib.request.urlopen(url, timeout=UPSTREAM_TIMEOUT) as response:
            response.read()
    except Exception as exc:  # URLError, timeout, reset, refused ...
        return 502, {
            "upstream": "error",
            "upstream_host": UPSTREAM_HOST,
            "upstream_ip": address,
            "stage": "connect",
            "error": "%s: %s" % (type(exc).__name__, exc),
        }
    return 200, {
        "upstream": "ok",
        "upstream_host": UPSTREAM_HOST,
        "upstream_ip": address,
        "latency_ms": round((time.monotonic() - started) * 1000, 1),
    }


class Handler(BaseHTTPRequestHandler):
    server_version = "checkout-api/1.0"

    def _reply(self, status, payload):
        body = json.dumps(payload, separators=(",", ":")).encode() + b"\n"
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        sys.stdout.write(json.dumps({"path": self.path, "result": payload},
                                    separators=(",", ":")) + "\n")
        sys.stdout.flush()
        return payload

    def do_GET(self):
        if self.path == "/healthz":
            self._reply(200, {"status": "ok"})
        elif self.path in ("/", "/readyz"):
            self._reply(*call_upstream())
        else:
            self._reply(404, {"error": "not found"})

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    sys.stdout.write("checkout-api on :%d, upstream %s:%d\n"
                     % (port, UPSTREAM_HOST, UPSTREAM_PORT))
    sys.stdout.flush()
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
