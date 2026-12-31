"""Loopback-only peers for the System Probe sample. No downloaded dependencies."""

import argparse
import base64
import hashlib
import socket
import struct
import threading
import signal
import time

ADDRESS = "127.0.0.1"
PACKET = struct.pack("<I", 3) + bytes((0, 128, 255))


def bind(udp, port):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM if udp else socket.SOCK_STREAM)
    sock.bind((ADDRESS, port))
    if not udp:
        sock.listen(4)
    return sock


def receive(conn, length):
    data = bytearray()
    while len(data) < length:
        part = conn.recv(length - len(data))
        if not part:
            raise ConnectionError
        data.extend(part)
    return bytes(data)


def frame(conn):
    opcode, size = receive(conn, 2)
    if not (size & 128) or size >= 254:
        raise ValueError("Expected a masked short message")
    mask = receive(conn, 4)
    return opcode, bytes(b ^ mask[i % 4] for i, b in enumerate(receive(conn, size & 127)))


def websocket(conn):
    data = bytearray()
    while not data.endswith(b"\r\n\r\n") and len(data) < 8192:
        data.extend(receive(conn, 1))
    headers = data.decode("ascii").split("\r\n")
    if headers[0] != "GET /echo HTTP/1.1":
        raise ValueError("Unexpected route")
    key = next(x.split(": ", 1)[1] for x in headers if x.lower().startswith("sec-websocket-key:"))
    # RFC 6455 fixes this digest for the HTTP upgrade handshake. It does not authenticate the peer.
    challenge = (key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")
    value = hashlib.sha1(challenge, usedforsecurity=False).digest()
    conn.sendall(b"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
                 b"Sec-WebSocket-Accept: " + base64.b64encode(value) + b"\r\n\r\n")
    opcode, text = frame(conn)
    if opcode != 129 or text.decode() != "Привет":
        raise ValueError("Wrong text")
    conn.sendall(bytes((1, 3)) + text[:3] + b"\x89\x01!" + bytes((128, len(text)-3)) + text[3:])
    if frame(conn) != (138, b"!") or frame(conn) != (130, PACKET):
        raise ValueError("Missing pong or binary")
    conn.sendall(bytes((130, len(PACKET))) + PACKET)
    frame(conn)


def accept(sock, web):
    while True:
        conn, _ = sock.accept()
        with conn:
            conn.settimeout(4)
            try:
                if web:
                    websocket(conn)
                else:
                    data = receive(conn, len(PACKET))
                    conn.sendall(data[:2])
                    time.sleep(0.06)
                    conn.sendall(data[2:])
                    conn.recv(32)
            except OSError:
                continue


def datagrams(sock):
    while True:
        data, address = sock.recvfrom(1024)
        sock.sendto(data, address)


def main():
    if hasattr(signal, "pthread_sigmask"):
        signal.pthread_sigmask(signal.SIG_UNBLOCK, [signal.SIGTERM])
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--random", action="store_true")
    parser.add_argument("--send", choices=("tcp", "udp"))
    parser.add_argument("--port", type=int)
    args = parser.parse_args()
    if args.send:
        port = args.port or (39054 if args.send == "tcp" else 39055)
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM if args.send == "tcp" else socket.SOCK_DGRAM) as sock:
            sock.settimeout(3)
            sock.connect((ADDRESS, port))
            sock.sendall(PACKET)
        print("sent", flush=True)
        return
    peers = [bind(i in (1, 4), 0 if args.random else 39051 + i) for i in range(5)]
    ports = [str(x.getsockname()[1]) for x in peers]
    peers[3].close()
    peers[4].close()
    threading.Thread(target=accept, args=(peers[0], False), daemon=True).start()
    threading.Thread(target=datagrams, args=(peers[1],), daemon=True).start()
    threading.Thread(target=accept, args=(peers[2], True), daemon=True).start()
    print(" ".join(ports), flush=True)
    threading.Event().wait()


if __name__ == "__main__":
    main()
