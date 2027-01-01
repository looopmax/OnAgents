"""Negative controls for the isolated account boundary check."""

from base64 import b64encode
from pathlib import Path
import tempfile
from urllib.parse import quote
import unittest

from account_audit import AccountAudit
from account_cluster import IrohHooks


class AccountAuditTests(unittest.TestCase):
    def test_iroh_observes_only_new_frames_and_consumed_markers(self):
        audit = AccountAudit()
        audit.protect("draft", "private-marker")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            hooks = IrohHooks(root)
            hooks.control({"action": "duplicate_live"})
            self.assertEqual(hooks.report(audit)["duplicates"], 0)
            (root / "duplicate").rename(root / "duplicated")
            (root / "sealed-1.bin").write_bytes(b"\x01" + b"x" * 92)
            first = hooks.report(audit)
            self.assertEqual(first, {"frames": 1, "duplicates": 1, "violations": [],
                                     "observed": ["sealed live frame"]})
            self.assertEqual(hooks.report(audit), first)
            (root / "sealed-2.bin").write_bytes(b"private-marker")
            second = hooks.report(audit)
            self.assertEqual(second["frames"], 2)
            self.assertEqual(second["violations"], ["draft", "invalid live broadcast"])
            for enabled in (True, False):
                hooks.control({"action": "resume_partition", "enabled": enabled})
                self.assertEqual((root / "partition").exists(), enabled)
            (root / "retried-receipt").touch()
            hooks.control({"action": "interrupt_next_receipt"})
            self.assertFalse(hooks.control({"action": "delivery_recovered"}))
            (root / "drop-receipt").rename(root / "dropped-id")
            self.assertTrue(hooks.control({"action": "delivery_interrupted"}))
            (root / "retried-receipt").touch()
            self.assertTrue(hooks.control({"action": "delivery_recovered"}))

    def test_marker_in_url_unexpected_field_or_base64_fails_without_echoing_content(self):
        audit = AccountAudit()
        audit.protect("file", "/workspace/private/demo")
        audit.protect("prompt", "仅供测试的指令")
        audit.protect("draft", "未发送的草稿")
        audit.observe("GET", "/rest/v1/agents?file=" + quote("/workspace/private/demo"), None)
        audit.observe("POST", "/rest/v1/agents", [{"name": "编辑", "instructions": "仅供测试的指令"}])
        audit.observe("POST", "/functions/v1/coordinator", {
            "action": "relay.push",
            "kind": "agent-chat-v1",
            "payload_b64": b64encode("未发送的草稿".encode()).decode(),
        })
        self.assertEqual(audit.report(), {
            "observed": ["agent-chat-v1"],
            "violations": ["draft", "file", "legacy task endpoint", "prompt", "unexpected agent field"],
        })

    def test_live_broadcast_rejects_storage_options_and_unsealed_content(self):
        sample = b64encode(b"\x01" + b"x" * 92).decode()
        packet = {"type": "broadcast", "event": "oa", "payload": {"sealed": sample}}
        frame = {"topic": "realtime:oa-dummy", "event": "broadcast", "ref": "2", "payload": packet}
        audit = AccountAudit()
        audit.protect("objective", "私密目标")
        audit.observe("WS", "/realtime/v1/websocket", frame)
        self.assertEqual(audit.report(), {"observed": ["sealed live frame"], "violations": []})
        for extra in ({"persist": True}, {"meta": {"replayed": True}},
                      {"payload": {"sealed": sample, "text": "私密目标"}},
                      {"payload": {"sealed": b64encode("私密目标".encode()).decode()}}):
            with self.subTest(field=next(iter(extra))):
                test = AccountAudit()
                test.protect("objective", "私密目标")
                test.observe("WS", "/realtime/v1/websocket", {**frame, "payload": {**packet, **extra}})
                self.assertFalse(test.report()["observed"])
                self.assertIn("invalid live broadcast", test.report()["violations"])
                if "payload" in extra:
                    self.assertIn("objective", test.report()["violations"])

    def test_legacy_relays_and_groups_are_rejected_even_if_empty(self):
        for path in ("relay_envelopes", "tasks", "group_events", "agent_session_events"):
            audit = AccountAudit()
            audit.observe("POST", "/rest/v1/" + path, [])
            self.assertEqual(audit.report()["violations"], ["legacy task endpoint"])

    def test_task_sync_detects_unrequested_fields_and_memory(self):
        audit = AccountAudit()
        audit.observe("GET", "/rest/v1/agent_sessions?select=updated_at", {})
        audit.observe("POST", "/functions/v1/coordinator", {
            "action": "session.push",
            "sessions": [{"memory": "unwanted"}],
            "events": [{"task_data": {"task": {"row": {"goal": "allowed"}, "drafts": []},
                                      "files": ["private"]}}],
        })
        self.assertEqual(audit.report(), {
            "observed": ["session.pull", "session.push"],
            "violations": ["legacy task endpoint", "session memory", "unexpected task field"],
        })

    def test_empty_or_malformed_relay_is_not_counted_as_evidence(self):
        audit = AccountAudit()
        for value in (None, "", "%%%"):
            audit.observe("POST", "/functions/v1/coordinator", {
                "action": "relay.push", "kind": "agent-group-v1", "payload_b64": value,
            })
        self.assertEqual(audit.report(), {"observed": [], "violations": ["invalid envelope", "legacy task endpoint"]})


if __name__ == "__main__":
    unittest.main()
