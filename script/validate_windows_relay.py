#!/usr/bin/env python3
"""Exercise the Windows Cloud relay transport against a local WebSocket fixture."""

import base64
import hashlib
import json
import os
import socketserver
import struct
import subprocess
import sys
import threading

HOST = "11111111-1111-1111-1111-111111111111"
WEBSOCKET_MAGIC = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def read_exact(reader, count):
    result = reader.read(count)
    if len(result) != count:
        raise EOFError
    return result


def receive(reader):
    first, second = read_exact(reader, 2)
    assert first & 0x80 and second & 0x80
    count = second & 0x7F
    if count == 126:
        count = struct.unpack("!H", read_exact(reader, 2))[0]
    elif count == 127:
        count = struct.unpack("!Q", read_exact(reader, 8))[0]
    assert count <= 256 * 1024
    mask = read_exact(reader, 4)
    content = read_exact(reader, count)
    return bytes(byte ^ mask[index % 4] for index, byte in enumerate(content))


def frame(payload, opcode, *, final=True):
    first = opcode | (0x80 if final else 0)
    if len(payload) < 126:
        return bytes([first, len(payload)]) + payload
    return bytes([first, 126]) + struct.pack("!H", len(payload)) + payload


class RelayFixture(socketserver.StreamRequestHandler):
    def handle(self):
        self.request.settimeout(8)
        headers = {}
        assert self.rfile.readline(512).startswith(b"GET /relay HTTP/1.1")
        for _ in range(32):
            line = self.rfile.readline(2048)
            if line == b"\r\n":
                break
            name, value = line.split(b":", 1)
            headers[name.lower()] = value.strip()
        accept = base64.b64encode(hashlib.sha1(headers[b"sec-websocket-key"] + WEBSOCKET_MAGIC).digest())
        self.wfile.write(
            b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            b"Sec-WebSocket-Accept: " + accept + b"\r\n\r\n"
        )
        try:
            hello = json.loads(receive(self.rfile))
        except (ConnectionResetError, EOFError):
            # The cancellation test closes a socket with an outstanding read.
            return
        assert hello["kind"] == "hello" and hello["ticket"] == "fixture-ticket" and hello["role"] == "peer"
        ready = json.dumps({"kind": "ready", "peerID": HOST}).encode()
        self.wfile.write(frame(ready, 1))
        sent = json.loads(receive(self.rfile))
        assert sent["target"] == "host" and base64.b64decode(sent["payload"]) == b"\xff" * (96 * 1024)
        data = base64.b64encode(b"f" * (96 * 1024)).decode()
        packet = json.dumps({"target": "peer", "source": HOST, "payload": data}).encode()
        for start in range(0, len(packet), 16 * 1024):
            end = min(start + 16 * 1024, len(packet))
            self.wfile.write(frame(packet[start:end], 2 if start == 0 else 0, final=end == len(packet)))
        try:
            self.rfile.read(1)
        except ConnectionResetError:
            pass


def main():
    if sys.platform != "win32":
        raise SystemExit("The Windows relay check requires Windows.")
    test_args = sys.argv[1:]
    with socketserver.ThreadingTCPServer(("127.0.0.1", 0), RelayFixture) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            endpoint = f"ws://127.0.0.1:{server.server_address[1]}/relay"
            environ = dict(os.environ, ADAENGINE_WINDOWS_RELAY_TEST_URL=endpoint)
            command = ["swift", "test", "--filter", "WindowsRelayFrameTests", *test_args]
            return subprocess.call(command, env=environ)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    raise SystemExit(main())
