#!/usr/bin/env python3
"""Log in to Supabase Auth and write a 0600 session file for OnAgents Host."""
import argparse
import json
import os
import sys
import tempfile
import time
import urllib.error
import urllib.request
from urllib.parse import urlparse


def allowed_base_url(url: str) -> bool:
    parsed = urlparse(url)
    if parsed.scheme == "https" and parsed.netloc:
        return True
    if parsed.scheme == "http" and parsed.hostname in ("127.0.0.1", "localhost", "::1"):
        return True
    return False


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


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", required=True, help="Supabase 项目 URL，例如 https://xxx.supabase.co")
    parser.add_argument("--anon-key", required=True, help="Supabase anon / publishable key")
    parser.add_argument("--email", help="邮箱（配合 --password）")
    parser.add_argument("--password", help="密码")
    parser.add_argument("--refresh-token", help="使用已有 refresh_token 换取新会话")
    parser.add_argument("--output", required=True, help="输出的会话 JSON 路径（权限 0600）")
    args = parser.parse_args()

    base = args.url.rstrip("/")
    if not allowed_base_url(base):
        print("错误：Supabase URL 必须为 https（仅本机调试允许 http://127.0.0.1）。", file=sys.stderr)
        return 2

    if args.refresh_token:
        grant = "refresh_token"
        payload = {"refresh_token": args.refresh_token}
    elif args.email and args.password:
        grant = "password"
        payload = {"email": args.email, "password": args.password}
    else:
        print("错误：请提供 --email 与 --password，或提供 --refresh-token。", file=sys.stderr)
        return 2

    req = urllib.request.Request(
        f"{base}/auth/v1/token?grant_type={grant}",
        data=json.dumps(payload).encode("utf-8"),
        headers={"apikey": args.anon_key, "Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            body = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        detail = err.read(200).decode("utf-8", errors="replace")
        print(f"登录失败（HTTP {err.code}）：{detail}", file=sys.stderr)
        return 1
    except (urllib.error.URLError, TimeoutError) as err:
        print(f"无法连接 Supabase：{err}", file=sys.stderr)
        return 1

    user = body.get("user") or {}
    user_id = user.get("id") or ""
    refresh_token = body.get("refresh_token") or ""
    access_token = body.get("access_token") or ""
    if not user_id or not refresh_token or not access_token:
        print("错误：Supabase 返回的会话缺少必要字段。", file=sys.stderr)
        return 1

    now = int(time.time())
    expires_at = body.get("expires_at") or (now + int(body.get("expires_in") or 3600))
    session = {
        "supabase_url": base,
        "anon_key": args.anon_key,
        "refresh_token": refresh_token,
        "access_token": access_token,
        "expires_at": int(expires_at),
        "user_id": user_id,
    }
    write_session(args.output, session)
    print(f"已写入会话文件：{os.path.abspath(args.output)}（权限 0600，user_id={user_id}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
