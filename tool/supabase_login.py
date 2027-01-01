#!/usr/bin/env python3
"""Read-only check for GitHub and verified email sign-in and the OnAgents coordinator."""
from __future__ import annotations

import argparse
from http.client import HTTPException
import json
import os
from pathlib import Path
import sys
import urllib.error
import urllib.request
from urllib.parse import urlparse


def project_path() -> Path:
    root = Path(os.environ.get("XDG_CONFIG_HOME", ""))
    if not root.is_absolute():
        root = Path.home() / ".config"
    return root / "onagents" / "supabase.json"


def project(url: str | None, key: str | None) -> tuple[str, str]:
    # Never combine an explicitly supplied host with a key from another project.
    if url is None and key is None:
        path = project_path()
        try:
            config = json.loads(path.read_text(encoding="utf-8"))
            url, key = config["supabase_url"], config["anon_key"]
        except (OSError, ValueError, KeyError, TypeError):
            raise ValueError(f"请配置 {path} 或同时传入 --url 和 --anon-key。") from None
    if not isinstance(url, str) or not isinstance(key, str) or not url or not key:
        raise ValueError("需要配套的项目地址和发布密钥，请同时指定 --url 和 --anon-key。")
    if not key.isascii() or not key.isprintable() or " " in key or key.startswith("sb_secret_"):
        raise ValueError("请使用 Supabase anon 或 publishable key。")
    base = url.rstrip("/")
    parsed = urlparse(base)
    local = parsed.scheme == "http" and parsed.hostname in ("127.0.0.1", "localhost", "::1")
    if (
        not parsed.hostname or parsed.username is not None or parsed.query or parsed.fragment
        or (parsed.scheme != "https" and not local) or any(c.isspace() for c in url)
    ):
        raise ValueError("请使用 HTTPS 项目地址，只有本机回环地址允许 HTTP。")
    return base, key


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def request_json(url: str, key: str) -> dict:
    req = urllib.request.Request(url, headers={"apikey": key, "Accept": "application/json"})
    with urllib.request.build_opener(NoRedirect).open(req, timeout=15) as resp:
        body = json.load(resp)
    if not isinstance(body, dict):
        raise ValueError("无效的 JSON 对象")
    return body


def auth_ready(settings: dict) -> bool:
    providers = settings.get("external")
    return (isinstance(providers, dict)
            and {k for k, v in providers.items() if v is True} in ({"github", "email"}, {"github", "email", "apple"})
            and settings.get("disable_signup") is False
            and settings.get("mailer_autoconfirm") is False)


def check_project(base: str, key: str) -> int:
    settings = request_json(f"{base}/auth/v1/settings", key)
    if not auth_ready(settings):
        print("请启用 GitHub 和邮箱登录，可选 Apple，允许注册并要求验证邮箱。", file=sys.stderr)
        return 1
    print("GitHub 与邮箱登录已开启，注册需要验证邮箱。")
    health = request_json(f"{base}/functions/v1/coordinator/health", key)
    if health.get("ok") is not True or health.get("service") != "onagents-coordinator":
        print("未收到 OnAgents 协调器的正常健康响应。", file=sys.stderr)
        return 1
    print("OnAgents 协调器可用。本次检查未登录或写入会话。")
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", help=f"Supabase 项目 URL，默认读取 {project_path()}")
    parser.add_argument("--anon-key", help="与 --url 一起指定的 Supabase anon / publishable key")
    parser.add_argument("--check", required=True, action="store_true", help="只检查 Auth 与协调器，不登录")
    args = parser.parse_args(argv)
    try:
        base, key = project(args.url, args.anon_key)
    except ValueError as err:
        print(f"项目配置错误（{err}）", file=sys.stderr)
        return 2
    try:
        return check_project(base, key)
    except urllib.error.HTTPError as err:
        print(f"检查失败（HTTP {err.code}）。", file=sys.stderr)
    except (OSError, HTTPException, ValueError):
        print("无法读取服务状态，请检查网络或项目配置。", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
