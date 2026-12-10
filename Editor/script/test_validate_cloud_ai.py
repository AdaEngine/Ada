"""The AI harness helpers, against a local HTTP server; the harness itself needs AIService and Billing."""

import base64
import hashlib
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import secrets
import threading
import time
import unittest

import validate_cloud_ai


class Process:
    def __init__(self, code=None):
        self.code = code

    def poll(self):
        return self.code


class Service(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        self.answer()

    def do_POST(self):
        self.answer()

    def answer(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.server.requests.append((self.command, self.path, self.headers.get("Authorization"), body))
        status = self.server.statuses.pop(0) if self.server.statuses else 200
        payload = json.dumps({"path": self.path}).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


class LocalServiceTests(unittest.TestCase):
    def setUp(self):
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Service)
        self.server.requests, self.server.statuses = [], []
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def test_call_posts_authorized_json_and_reads_the_reply(self):
        self.assertEqual(validate_cloud_ai.call(self.base, "/v1/ai", "token", {"value": 1}), {"path": "/v1/ai"})
        method, path, authorization, body = self.server.requests[0]
        self.assertEqual((method, path, authorization), ("POST", "/v1/ai", "Bearer token"))
        self.assertEqual(json.loads(body), {"value": 1})

    def test_call_without_a_body_reads_with_get(self):
        validate_cloud_ai.call(self.base, "/v1/ai", "token")
        self.assertEqual(self.server.requests[0][0], "GET")

    def test_call_rejects_an_error_status(self):
        self.server.statuses = [403]
        with self.assertRaises(OSError):
            validate_cloud_ai.call(self.base, "/v1/ai", "token")

    def test_readiness_waits_for_a_successful_health_reply(self):
        self.server.statuses = [503, 503]
        validate_cloud_ai.ready(self.base, Process())
        self.assertEqual([request[1] for request in self.server.requests], ["/health/ready"] * 3)

    def test_readiness_reports_a_service_that_exited(self):
        with self.assertRaisesRegex(RuntimeError, "exited"):
            validate_cloud_ai.ready(self.base, Process(code=1))


class SessionTokenTests(unittest.TestCase):
    def test_token_is_signed_for_the_session(self):
        secret = secrets.token_hex(16)
        header, payload, signature = validate_cloud_ai.jwt("owner", "session", secret).split(".")
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        self.assertEqual((claims["sub"], claims["sid"], claims["aud"]), ("owner", "session", "adaengine-api"))
        self.assertGreater(claims["exp"], time.time())
        expected = hmac.new(secret.encode(), f"{header}.{payload}".encode(), hashlib.sha256).digest()
        self.assertEqual(signature, base64.urlsafe_b64encode(expected).decode().rstrip("="))


if __name__ == "__main__":
    unittest.main()
