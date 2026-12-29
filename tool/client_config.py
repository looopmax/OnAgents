"""Validate public login configuration and read the shared client build number."""

import argparse
import json
from pathlib import Path
import re
from urllib.parse import urlsplit

from supabase_login import project


def client_version() -> tuple[str, int]:
    text = (Path(__file__).resolve().parents[1] / "apps/client/pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"^version:\s+(\d+\.\d+\.\d+)\+(\d+)$", text, re.M)
    if not match:
        raise ValueError("Expected X.Y.Z+N in the client pubspec.")
    return match[1], int(match[2])


def validate_config(path: Path) -> Path:
    try:
        values = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(values, dict) or set(values) != {"supabase_url", "anon_key"}:
            raise ValueError
        base, key = project(values["supabase_url"], values["anon_key"])
        if (
            not re.fullmatch(r"sb_publishable_[A-Za-z0-9_\-]+", key)
            or urlsplit(base).path
            or base != values["supabase_url"].rstrip("/")
            or values["supabase_url"] not in (base, base + "/")
        ):
            raise ValueError
    except (OSError, ValueError, TypeError) as exc:
        raise ValueError(
            "构建文件只能包含项目根地址 supabase_url 和公开的 anon_key (sb_publishable_)。"
        ) from exc
    return path.resolve()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    args = parser.parse_args()
    try:
        print(validate_config(args.config))
    except ValueError as error:
        parser.error(str(error))
