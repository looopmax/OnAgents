"""Loopback-only Phoenix v1 subset, one HTTP upgrade per foreground link.

No durable mailbox, replay endpoint, message cache or request-body logs.
Fault injection duplicates a frame while forwarding it or severs its socket.
"""
import base64
import hashlib
import json
import socket
import struct
import threading
from urllib.parse import parse_qs, urlsplit


def read(stream):
    data = bytearray()
    while True:
        first, length = stream.read(2)
        opcode = first & 15
        if opcode == 8:
            return None
        if opcode not in (0, 1) or not length & 128:
            raise ValueError
        length &= 127
        if length in (126, 127):
            length = int.from_bytes(stream.read(2 if length == 126 else 8), "big")
        if len(data) + length > 262144:
            raise ValueError
        mask = stream.read(4)
        part = stream.read(length)
        if len(part) != length or len(mask) != 4:
            raise ValueError
        data.extend(b ^ mask[i % 4] for i, b in enumerate(part))
        if first & 128:
            return json.loads(data)


def write(sock, data):
    payload = json.dumps(data, separators=(",", ":")).encode()
    length = len(payload)
    if length < 126:
        header = bytes([length])
    elif length < 65536:
        header = b"\x7e" + struct.pack(">H", length)
    else:
        header = b"\x7f" + struct.pack(">Q", length)
    sock.sendall(b"\x81" + header + payload)


class LiveHub:
    def __init__(self):
        self.lock = threading.Lock()
        self.peers = {}
        self.frames = self.duplicates = self.rejoins = 0
        self.cut_sender = None
        self.cut_when = None
        self.armed = False
        self.phone_only = False
        self.halted = False
        self.phone_offline = False
        self.repeat = 0
        self.partitioned = False
        self.disconnected = False
        self.recovered = False

    def close(self):
        with self.lock:
            for sock in self.peers:
                try:
                    sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
            self.peers.clear()

    def duplicate_next(self):
        with self.lock:
            self.repeat = 6

    def reconnect_phone(self):
        with self.lock:
            self.phone_offline = False

    def interrupt(self, *, phone_only=False, cut_when=None):
        # Probe, proof of presence, then ciphertext. Drop the data sender
        # before the peer can return a receipt. No access to sealed headers.
        with self.lock:
            self.cut_sender = None
            self.armed = True
            self.phone_only = phone_only
            self.cut_when = cut_when
            self.disconnected = self.recovered = False

    def serve(self, handler, fixture, key):
        handler.close_connection = True
        sock = handler.connection
        query = parse_qs(urlsplit(handler.path).query)
        if handler.headers.get("Upgrade", "").lower() != "websocket" or query != {"apikey": [key], "vsn": ["1.0.0"]}:
            handler.send_error(400)
            return
        nonce = handler.headers["Sec-WebSocket-Key"]
        accept = base64.b64encode(hashlib.sha1(
            (nonce + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        sock.settimeout(50)
        handler.protocol_version = "HTTP/1.1"
        handler.send_response(101)
        handler.send_header("Upgrade", "websocket")
        handler.send_header("Connection", "Upgrade")
        handler.send_header("Sec-WebSocket-Accept", accept)
        handler.end_headers()
        try:
            join = read(handler.rfile)
            if not isinstance(join, dict) or join.get("event") != "phx_join":
                return
            payload = join["payload"]
            phone = payload.get("access_token") in getattr(fixture, "_safari_access", ())
            principal = fixture._tokens.get(payload.get("access_token"))
            if not principal:
                return
            owner = str(fixture._users[principal]["id"])
            topic = "realtime:oa-" + hashlib.sha256(
                b"OnAgents transient account channel v1\0" + owner.encode()).hexdigest()
            if join.get("topic") != topic or payload.get("config") != {
                "broadcast": {"ack": False, "self": False},
                "private": False, "presence": {"enabled": False}, "postgres_changes": [],
            }:
                return
            with self.lock:
                if self.halted or (phone and self.phone_offline):
                    return
                self.peers[sock] = topic
                if self.disconnected and (phone or not self.phone_only):
                    self.rejoins += 1
                write(sock, {"event": "phx_reply", "topic": topic, "ref": join["ref"],
                             "payload": {"status": "ok", "response": {}}})
            del join, payload
            while True:
                data = read(handler.rfile)
                if data is None:
                    return
                with self.lock:
                    if data["topic"] == "phoenix" and data["event"] == "heartbeat":
                        write(sock, {"event": "phx_reply", "topic": "phoenix", "ref": data["ref"],
                                     "payload": {"status": "ok", "response": {}}})
                        continue
                    if data["event"] != "broadcast" or data["topic"] != topic:
                        return
                    if fixture._audit:
                        fixture._audit.observe("WS", "/realtime/v1/websocket", data)
                    self.frames += 1
                    if self.partitioned:
                        continue
                    if self.disconnected and self.rejoins and (phone or not self.phone_only):
                        self.recovered = True
                    # The upgraded client also emits presence, resume and
                    # directory traffic. Cut the return path only once the
                    # receiving test Host has durably accepted a new turn.
                    if self.armed and self.cut_when is not None:
                        if phone:
                            self.cut_sender = sock
                        elif self.cut_sender is not None and self.cut_when():
                            sender = self.cut_sender
                            self.cut_sender = self.cut_when = None
                            self.armed = False
                            self.disconnected = self.phone_offline = True
                            self.rejoins = 0
                            self.peers.pop(sender, None)
                            try:
                                sender.shutdown(socket.SHUT_RDWR)
                            except OSError:
                                pass
                    copies = 1 + int(self.repeat > 0)
                    if self.repeat:
                        self.repeat -= 1
                        self.duplicates += 1
                    for peer, channel in list(self.peers.items()):
                        if channel == topic and peer is not sock:
                            try:
                                for _ in range(copies):
                                    write(peer, {"topic": topic, "event": "broadcast",
                                                 "ref": None, "payload": data["payload"]})
                            except OSError:
                                self.peers.pop(peer, None)
                    del data
                    # Other connections may also be probing. Count frames
                    # from the initiating connection, never the whole room.
                    if self.cut_when is not None or self.armed and self.phone_only and not phone:
                        continue
                    if self.armed and self.cut_sender is None:
                        self.cut_sender = sock
                    elif self.armed and self.cut_sender is sock:
                        self.cut_sender = None
                        self.armed = False
                        self.disconnected = True
                        self.phone_offline = self.phone_only
                        self.rejoins = 0
                        self.peers.pop(sock, None)
                        return
        except (ConnectionError, OSError, ValueError, KeyError, TypeError):
            pass
        finally:
            with self.lock:
                self.peers.pop(sock, None)
