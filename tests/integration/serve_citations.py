#!/usr/bin/env python3
"""Inspect a citation at the model boundary of a disposable desktop Host."""
import json
from pathlib import Path
import sys
import tempfile

from account_audit import AccountAudit
from account_fixture import AccountFixture
from check_workspace_upgrade import directory, launch, require
from inference_fixture import InferenceFixture


def run(binary: Path, home: Path) -> None:
    audit = AccountAudit()
    excerpt = "遇到重名设备时，请先核对设备指纹。"
    private = ["本地联测备忘", "group/checklist", "检查未发送的草稿", "不要移交的记录"]
    for index, marker in enumerate(private + [excerpt]):
        audit.protect(f"local-only-{index}", marker)
    with AccountFixture(audit) as account, InferenceFixture() as ai:
        config = account.sign_in(home, "shared")
        user = json.loads(config.read_text())["user_id"]
        ai.configure(home, "小棠")
        with launch(binary, home):
            print(json.dumps({"socket": str(directory(home) / "host.sock"), "user": user}), flush=True)
            if sys.stdin.readline().strip() != "done":
                return
            require(ai.count("小棠") == 1, "preview or cancellation started inference")
            prompt = "\n".join(ai.texts_at("小棠", 1))
            require(prompt.count("「引用 · 发送时摘录」\n" + excerpt) == 1,
                    "model did not receive exactly one reviewed excerpt")
            require(not any(marker in prompt for marker in private), "metadata, draft or unselected text reached model")
            require(not audit.report()["violations"], "quote or draft reached account API")
            print("PASS  one reviewed excerpt, no private context, no draft or account API disclosure", file=sys.stderr)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="oa-cite-") as tmp:
        run(Path(sys.argv[1]).resolve(strict=True), Path(tmp))
