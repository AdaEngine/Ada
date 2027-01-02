"""Loopback-only transport fixture for Studio. This is not a model or a plugin dependency."""

import argparse
import hashlib
import json
import signal
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, _format, *_args):
        # Do not log prompts, headers or URLs.
        pass

    def do_GET(self):
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/undeclared")
            self.end_headers()
            return
        if self.path == "/undeclared":
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"redirected")
            return
        if self.path not in {"/bytes", "/slow", "/changed", "/transfer"}:
            self.send_error(404)
            return
        data = bytes(range(256))
        start = 0
        if "Range" in self.headers:
            value = self.headers["Range"]
            if not value.startswith("bytes=") or not value.endswith("-") or not value[6:-1].isdigit():
                self.send_error(416)
                return
            start = int(value[6:-1])
            if start >= len(data):
                self.send_error(416)
                return
        self.send_response(206 if start else 200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(data) - start))
        tag = '"' + hashlib.sha256(data).hexdigest() + '"'
        if start and self.headers.get("If-Range") != tag:
            self.send_error(400)
            return
        self.send_header("ETag", '"different"' if start and self.path == "/changed" else tag)
        if start:
            self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
        self.end_headers()
        try:
            if self.path == "/transfer":
                for offset in range(start, len(data), 16):
                    self.wfile.write(data[offset:offset+16])
                    self.wfile.flush()
                    time.sleep(0.35)
            elif not start and self.path in {"/slow", "/changed"}:
                self.wfile.write(data[:128])
                self.wfile.flush()
                time.sleep(1.0)
                # If the plugin didn't resume the range, this is deliberately wrong.
                self.wfile.write(bytes(128))
            else:
                self.wfile.write(data[start:])
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_POST(self):
        if self.path != "/api/generate":
            self.send_error(404)
            return
        self.connection.settimeout(5)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 65_536:
                raise ValueError
            body = json.loads(self.rfile.read(length))
            if not isinstance(body, dict) or set(body) != {"prompt", "model", "stream"} or body["stream"] is not True:
                raise ValueError
            if not all(isinstance(body[key], str) for key in ("model", "prompt")):
                raise ValueError
        except (ValueError, OSError):
            self.send_error(400)
            return
        if body["model"] == "stall":
            time.sleep(5)
        records = '{"response":"Привет","done":false}\n{"response":"!","done":true}\n'.encode()
        if body["model"] == "alternate":
            records = records.replace(b"response", b"answer")
        elif body["model"] == "malformed":
            records = b"{broken}\n"
        elif body["model"] == "error":
            records = b'{"error":"missing model"}\n'
        try:
            self.send_response(200)
            self.send_header("Content-Type", "application/x-ndjson")
            self.send_header("Content-Length", str(len(records)))
            self.end_headers()
            for chunk in (records[:14], records[14:43], records[43:]):
                self.wfile.write(chunk)
                self.wfile.flush()
                time.sleep(0.1)
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    if hasattr(signal, "pthread_sigmask"):
        signal.pthread_sigmask(signal.SIG_UNBLOCK, [signal.SIGTERM])
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=11434)
    args = parser.parse_args()
    with ThreadingHTTPServer(("127.0.0.1", args.port), Fixture) as server:
        print(f"Fixture listening on 127.0.0.1:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
