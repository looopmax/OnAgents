"""Negative controls for the isolated account boundary check."""

from base64 import b64encode
from urllib.parse import quote
import unittest

from account_audit import AccountAudit


class AccountAuditTests(unittest.TestCase):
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
            "violations": ["draft", "file", "prompt", "unexpected agent field"],
        })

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
            "violations": ["session memory", "unexpected task field"],
        })

    def test_empty_or_malformed_relay_is_not_counted_as_evidence(self):
        audit = AccountAudit()
        for value in (None, "", "%%%"):
            audit.observe("POST", "/functions/v1/coordinator", {
                "action": "relay.push", "kind": "agent-group-v1", "payload_b64": value,
            })
        self.assertEqual(audit.report(), {"observed": [], "violations": ["invalid envelope"]})


if __name__ == "__main__":
    unittest.main()
