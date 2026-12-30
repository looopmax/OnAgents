#!/usr/bin/env python3
"""Serve one disposable desktop to private_facts_ui_test.dart."""
from __future__ import annotations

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
    for key, marker in [("user source", "我喜欢简洁的要点"), ("private fact", "三条以内"),
                        ("correction", "不超过两句"), ("search query", "哪天发版")]:
        audit.protect(key, marker)
    with AccountFixture(audit) as account, InferenceFixture() as ai:
        config = account.sign_in(home, "shared")
        user = json.loads(config.read_text())["user_id"]
        ai.configure(home, "小棠")
        with launch(binary, home):
            print(json.dumps({"socket": str(directory(home) / "host.sock"), "user": user}), flush=True)
            if sys.stdin.readline().strip() != "done":
                return
            require(ai.count("小棠") == 5, "unexpected number of model calls")
            prompts = ["\n".join(ai.texts_at("小棠", i)) for i in range(1, 6)]
            require(["三条以内" in text for text in prompts] == [False, False, True, False, False],
                    "private fact was omitted or reused without selection")
            require(all("不超过两句" not in text for text in prompts),
                    "unused correction reached model")
            require(all("我喜欢简洁的要点" not in text for text in prompts[3:]),
                    "prior context crossed the boundary")
            require(all("哪天发版" not in text for text in prompts), "search query reached model")
            require(not audit.report()["violations"], "private material appeared in the account API")
            print("PASS  only the selected reply used the private fact, search remained local", file=sys.stderr)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="oa-memory-") as tmp:
        run(Path(sys.argv[1]).resolve(strict=True), Path(tmp))
