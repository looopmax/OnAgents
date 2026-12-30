#!/usr/bin/env python3
"""Observe real requests made by the Harness during generation_ui_test.dart."""
from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import sys
import tempfile

from account_audit import AccountAudit
from account_fixture import AccountFixture
from check_workspace_upgrade import directory, launch, require
from inference_fixture import InferenceFixture


def run(binary: Path, home: Path) -> None:
    audit = AccountAudit()
    with AccountFixture(audit) as account, InferenceFixture() as ai:
        session = account.sign_in(home, "shared")
        user = json.loads(session.read_text())["user_id"]
        path = ai.configure(home, "小棠")
        cfg = json.loads(path.read_text())
        for k in ("model", "api_key", "base_url"):
            audit.protect(k, cfg[k])
        for k in ("temperature_tenths", "model_id", "独立参数验证"):
            audit.protect(k, k)
        model = os.environ.get("ONAGENTS_TEST_GGUF")
        if model:
            shutil.copyfile(model, path.parent / "Qwen3-1.7B-Q4_K_M.gguf")
        with launch(binary, home):
            print(json.dumps({"socket": str(directory(home) / "host.sock"), "user": user,
                              "local": bool(model)}), flush=True)
            if sys.stdin.readline().strip() != "rotate":
                return
            require(ai.parameters("小棠") == [("fixture-model", 1.2, 256), ("fixture-model", .7, 1024)],
                    "over-budget request forwarded or tuning applied to another agent")
            cfg["model"] = "changed-model"
            audit.protect("changed model", cfg["model"])
            tmp = path.with_suffix(".tmp")
            tmp.write_text(json.dumps(cfg))
            tmp.chmod(0o600)
            tmp.replace(path)
            print("updated", flush=True)
            if sys.stdin.readline().strip() != "done":
                return
            require(ai.count("小棠") == 3, "unexpected number of model calls")
            require(ai.parameters("小棠")[-1] == ("changed-model", .7, 1024),
                    "stale tuning crossed model boundary")
            require(not any("字" * 100 in s for s in ai.last_texts("小棠")), "failed chat entered history")
            require(not audit.report()["violations"], "private configuration appeared in account API")
            print("PASS  independent parameters, no over-budget call, model switch and privacy", file=sys.stderr)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="oa-generation-") as tmp:
        run(Path(sys.argv[1]).resolve(strict=True), Path(tmp))
