"""Observe only the local fixture's directory and coordinator requests.

Keep synthetic markers in memory, report only flags and category labels.
Do not log request bodies or inspect authorization headers.
The inference server is a separate destination with different allowed data.
"""

from base64 import b64decode
import binascii
import json
import threading
from urllib.parse import unquote_plus, urlsplit


class AccountAudit:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._private: dict[bytes, str] = {}
        self._violations: set[str] = set()
        self._observed: set[str] = set()

    def protect(self, label: str, marker: str) -> None:
        if not marker:
            raise ValueError("An audit marker cannot be empty")
        with self._lock:
            self._private[marker.encode()] = label

    def observe(self, method: str, target: str, body: object) -> None:
        path = urlsplit(target).path
        request = unquote_plus(target) + '\n' + json.dumps(body, ensure_ascii=False)
        samples = [request.encode()]
        with self._lock:
            if method == "WS":
                try:
                    packet = body["payload"]
                    raw = packet["payload"]
                    if (set(body) != {"topic", "event", "ref", "payload"} or body["event"] != "broadcast"
                        or set(packet) != {"type", "event", "payload"} or packet["type"] != "broadcast"
                        or packet["event"] != "oa" or set(raw) != {"sealed"}):
                        raise ValueError
                    decoded = b64decode(raw["sealed"], validate=True)
                    samples.append(decoded)
                    if not (61 < len(decoded) <= 180061 and decoded[0] == 1):
                        raise ValueError
                    self._observed.add("sealed live frame")
                except (KeyError, TypeError, ValueError, binascii.Error):
                    self._violations.add("invalid live broadcast")
            if path in {"/rest/v1/" + name for name in (
                "agent_sessions", "agent_session_events", "tasks", "task_steps", "artifacts",
                "groups", "group_members", "group_events", "relay_envelopes")} or (
                path == "/functions/v1/coordinator" and isinstance(body, dict) and body.get("action") != "net.whoami"):
                self._violations.add("legacy task endpoint")
            if method == "POST" and path == "/rest/v1/devices":
                self._observed.add("device")
            if method == "POST" and path == "/rest/v1/agents":
                for row in body if isinstance(body, list) else [body]:
                    if not isinstance(row, dict):
                        continue
                    if set(row) - {"id", "user_id", "device_id", "agent_key", "name", "workspace_id", "created_at"}:
                        self._violations.add("unexpected agent field")
                    if row.get("name") == "远端编辑":
                        self._observed.add("published name")
                    if row.get("workspace_id") == "retired":
                        self._observed.add("withdrawal")
            if path in ("/rest/v1/agent_sessions", "/rest/v1/agent_session_events"):
                self._observed.add("session.pull")
            if isinstance(body, dict) and body.get("action") == "session.push":
                self._observed.add("session.push")
                if any(row.get("memory") is not None for row in body.get("sessions", [])):
                    self._violations.add("session memory")
                for event in body.get("events", []):
                    data = event.get("task_data", {})
                    task = data.get("task", {})
                    drafts = task.get("drafts", [])
                    if (set(data) != {"task"} or set(task) != {"row", "drafts"} or
                            set(task["row"]) != {"goal"} or len(drafts) > 1 or
                            any(set(d) != {"text"} for d in drafts)):
                        self._violations.add("unexpected task field")
            if isinstance(body, dict) and body.get("action") == "relay.push":
                # Encoding alone must not hide cleartext from the check.
                try:
                    payload = b64decode(body.get("payload_b64", ""), validate=True)
                except (binascii.Error, TypeError, ValueError):
                    payload = b""
                if not payload:
                    self._violations.add("invalid envelope")
                elif body.get("kind") in ("agent-chat-v1", "agent-group-v1", "agent-settings-v1", "host-status-v1", "device-name-v1", "device-harness-v1"):
                    self._observed.add(body["kind"])
                samples.append(payload)
            for marker, label in self._private.items():
                if any(marker in sample for sample in samples):
                    self._violations.add(label)

    def report(self) -> dict[str, list[str]]:
        with self._lock:
            return {"observed": sorted(self._observed), "violations": sorted(self._violations)}
