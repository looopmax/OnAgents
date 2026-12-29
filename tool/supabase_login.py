#!/usr/bin/env python3
"""Check a Supabase project or log in and write a 0600 OnAgents Host session."""
from __future__ import annotations

import argparse
import getpass
from http.client import HTTPException
import json
import os
from pathlib import Path
import sys
import tempfile
import time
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


def request_json(url: str, key: str, payload: dict | None = None) -> dict:
    req = urllib.request.Request(url, headers={"apikey": key, "Accept": "application/json"})
    if payload is not None:
        req.data = json.dumps(payload).encode("utf-8")
        req.add_header("Content-Type", "application/json")
    with urllib.request.build_opener(NoRedirect).open(req, timeout=15) as resp:
        body = json.load(resp)
    if not isinstance(body, dict):
        raise ValueError("无效的 JSON 对象")
    return body


def check_project(base: str, key: str) -> int:
    settings = request_json(f"{base}/auth/v1/settings", key)
    providers = settings.get("external")
    if not isinstance(providers, dict):
        print("无法确认 Supabase Auth 配置。", file=sys.stderr)
        return 1
    print("Supabase Auth 可用，邮箱登录" + ("已开启。" if providers.get("email") else "未开启。"))
    health = request_json(f"{base}/functions/v1/coordinator/health", key)
    if health.get("ok") is not True or health.get("service") != "onagents-coordinator":
        print("未收到 OnAgents 协调器的正常健康响应。", file=sys.stderr)
        return 1
    print("OnAgents 协调器可用。本次检查未登录或写入会话。")
    return 0


def write_session(path: str, data: dict) -> None:
    parent = os.path.dirname(os.path.abspath(path)) or "."
    os.makedirs(parent, mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".supabase-session-", dir=parent)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", help=f"Supabase 项目 URL，默认读取 {project_path()}")
    parser.add_argument("--anon-key", help="与 --url 一起指定的 Supabase anon / publishable key")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="只检查 Auth 与协调器，不登录")
    mode.add_argument("--email", help="邮箱（在终端中可交互输入密码）")
    mode.add_argument("--refresh-token", help="使用已有 refresh_token 换取新会话")
    parser.add_argument("--password", help="密码，建议在终端按提示输入")
    parser.add_argument("--output", help="登录时指定会话 JSON 路径（权限 0600）")
    args = parser.parse_args(argv)
    if args.password is not None and not args.email:
        parser.error("--password 需要配合 --email。")
    if args.check:
        if args.output is not None:
            parser.error("--check 不接受 --output。")
    elif not args.output or Path(args.output).resolve() == project_path().resolve():
        parser.error("请用 --output 指定与项目配置分开的会话文件。")
    try:
        base, key = project(args.url, args.anon_key)
    except ValueError as err:
        print(f"项目配置错误（{err}）", file=sys.stderr)
        return 2

    if args.refresh_token:
        grant = "refresh_token"
        payload = {"refresh_token": args.refresh_token}
    elif args.email:
        password = args.password
        if password is None and sys.stdin.isatty():
            try:
                password = getpass.getpass(f"{base} 的账号密码（输入隐藏） ")
            except (EOFError, KeyboardInterrupt):
                return 2
        if not password:
            parser.error("请在交互式终端输入密码，或提供 --password。")
        grant = "password"
        payload = {"email": args.email, "password": password}
    elif not args.check:
        parser.error("请提供 --email 或 --refresh-token。")

    try:
        if args.check:
            return check_project(base, key)
        body = request_json(f"{base}/auth/v1/token?grant_type={grant}", key, payload)
    except urllib.error.HTTPError as err:
        print(f"Supabase 请求失败（HTTP {err.code}）。", file=sys.stderr)
        return 1
    except (OSError, ValueError, HTTPException):
        print("无法连接 Supabase 或响应格式无效。", file=sys.stderr)
        return 1

    user = body.get("user")
    user_id = user.get("id") if isinstance(user, dict) else None
    refresh_token = body.get("refresh_token")
    access_token = body.get("access_token")
    if not all(isinstance(s, str) and s.strip() for s in (user_id, refresh_token, access_token)):
        print("Supabase 返回的会话缺少必要字段。", file=sys.stderr)
        return 1

    try:
        expires_at = int(body.get("expires_at") or (time.time() + int(body.get("expires_in") or 3600)))
    except (TypeError, ValueError, OverflowError):
        print("Supabase 返回的会话有效期无效。", file=sys.stderr)
        return 1
    session = {
        "supabase_url": base,
        "anon_key": key,
        "refresh_token": refresh_token,
        "access_token": access_token,
        "expires_at": expires_at,
        "user_id": user_id,
    }
    write_session(args.output, session)
    print(f"已写入会话文件 {os.path.abspath(args.output)}（权限 0600）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
