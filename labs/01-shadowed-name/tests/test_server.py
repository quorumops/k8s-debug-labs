#!/usr/bin/env python3
"""Behaviour tests for app/server.py. No cluster needed.

    python3 labs/01-shadowed-name/tests/test_server.py

Each case starts the app as a real process on a free port and talks HTTP to it,
so it tests the same code path the lab runs, including the failure reports the
lab depends on.
"""
import json
import os
import socket
import subprocess
import sys
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER = os.path.join(HERE, "..", "app", "server.py")


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Upstream(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"ledger-api-ok\n"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        pass


class ServerTest(unittest.TestCase):
    def start_app(self, host, port):
        self.app_port = free_port()
        env = dict(os.environ, UPSTREAM_HOST=host, UPSTREAM_PORT=str(port),
                   PORT=str(self.app_port), PYTHONUNBUFFERED="1")
        self.proc = subprocess.Popen([sys.executable, SERVER], env=env,
                                     stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True)
        for _ in range(100):
            if self.proc.poll() is not None:
                self.fail("app exited during startup: %s" % self.proc.communicate()[0])
            try:
                self.get("/healthz")
                self.assertIsNone(self.proc.poll(), "app exited after answering")
                return
            except OSError:
                time.sleep(0.05)
        self.fail("app did not start")

    def tearDown(self):
        if getattr(self, "proc", None):
            self.proc.terminate()
            self.proc.wait(timeout=5)
            if self.proc.stdout:
                self.proc.stdout.close()

    def get(self, path):
        try:
            with urllib.request.urlopen("http://127.0.0.1:%d%s"
                                        % (self.app_port, path), timeout=5) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def test_upstream_up(self):
        up = ThreadingHTTPServer(("127.0.0.1", 0), Upstream)
        threading.Thread(target=up.serve_forever, daemon=True).start()
        self.start_app("127.0.0.1", up.server_address[1])
        status, body = self.get("/")
        self.assertEqual(status, 200, body)
        self.assertEqual(body["upstream"], "ok")
        self.assertEqual(body["upstream_ip"], "127.0.0.1")
        status, body = self.get("/readyz")
        self.assertEqual(status, 200)

    def test_upstream_refused_reports_the_address(self):
        port = free_port()  # nothing is listening here
        self.start_app("127.0.0.1", port)
        status, body = self.get("/")
        self.assertEqual(status, 502)
        self.assertEqual(body["stage"], "connect")
        self.assertEqual(body["upstream_ip"], "127.0.0.1")
        self.assertIn("refused", body["error"].lower())
        self.assertEqual(self.get("/readyz")[0], 502)
        self.assertEqual(self.get("/healthz")[0], 200)

    def test_name_that_does_not_resolve(self):
        self.start_app("no-such-name.invalid", 8080)
        status, body = self.get("/")
        self.assertEqual(status, 502)
        self.assertEqual(body["stage"], "resolve")
        self.assertNotIn("upstream_ip", body)


if __name__ == "__main__":
    unittest.main(verbosity=2)
