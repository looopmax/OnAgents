#!/usr/bin/env python3
"""Inspect or apply only the OnAgents cloud project's GitHub and verified email sign-in settings."""
from __future__ import annotations

import argparse
import base64
import hashlib
from http.client import HTTPException
import json
import os
import secrets
import sys
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import build_opener, HTTPCookieProcessor, Request

from supabase_login import NoRedirect

PROJECT = "ayfuibribjgawvkhyxpj"
AUTH = f"https://api.supabase.com/v1/projects/{PROJECT}/config/auth"
PUBLIC_AUTH = f"https://{PROJECT}.supabase.co/auth/v1"
RETURNS = (
    "http://127.0.0.1:53682/auth/callback",
    "dev.looopmax.onagents://auth/callback",
)


def _location(client, url: str) -> str:
    """Read a single 302 without following or printing its sensitive Location."""
    try:
        with client.open(Request(url, headers={"Accept": "text/html"}), timeout=20):
            raise ValueError("Expected an OAuth redirect")
    except HTTPError as error:
        with error:
            if error.code != 302 or not error.headers.get("Location"):
                raise
            return error.headers["Location"]


def check_return(destination: str) -> bool:
    # Only contact this project's public Auth endpoints. No management token,
    # GitHub session, user credentials, code exchange or navigation to the app.
    client = build_opener(NoRedirect, HTTPCookieProcessor())
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(secrets.token_urlsafe(48).encode("ascii")).digest()
    ).decode("ascii").rstrip("=")
    start = urlencode({
        "provider": "github", "redirect_to": destination,
        "code_challenge": challenge, "code_challenge_method": "s256",
    })
    github = urlsplit(_location(client, f"{PUBLIC_AUTH}/authorize?{start}"))
    query = parse_qs(github.query)
    state = query.get("state", [])
    if (
        github._replace(query="", fragment="").geturl() != "https://github.com/login/oauth/authorize"
        or query.get("redirect_uri") != [f"{PUBLIC_AUTH}/callback"]
        or len(state) != 1
    ):
        return False
    refusal = urlencode({"error": "access_denied", "error_description": "User denied access.",
                         "state": state[0]})
    result = urlsplit(_location(client, f"{PUBLIC_AUTH}/callback?{refusal}"))
    # A provider can be enabled while Auth silently substitutes the Site URL.
    return (result._replace(query="", fragment="").geturl() == destination
            and parse_qs(result.query).get("error") == ["access_denied"])


def auth_config(token: str, patch: dict | None = None) -> dict:
    # This endpoint can return OAuth secrets. Never log its body, even on error.
    request = Request(
        AUTH,
        data=None if patch is None else json.dumps(patch).encode(),
        method="GET" if patch is None else "PATCH",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    with build_opener(NoRedirect).open(request, timeout=20) as response:
        if patch is not None:
            return {}
        return json.load(response)


def changes(config: dict) -> dict:
    if not isinstance(config, dict) or config.get("external_github_enabled") is not True:
        raise ValueError("尚未确认 GitHub 已启用，保留现有登录方式。")
    if (any(type(config.get(name)) is not bool for name in
            ("external_email_enabled", "mailer_autoconfirm", "disable_signup"))
            or "uri_allow_list" not in config):
        raise ValueError("无法确认现有邮箱及返回地址设置，未改动配置。")
    original = config["uri_allow_list"]
    if original is not None and not isinstance(original, str):
        raise ValueError("无法确认返回地址格式，未改动配置。")
    urls = [s.strip() for s in (original or "").split(",") if s.strip()]
    missing = [url for url in RETURNS if url not in urls]
    patch = {}
    if missing:
        patch["uri_allow_list"] = ",".join(urls + missing)
    # Change email delivery and confirmation together, never allow unverified registrations.
    for name, desired in (("external_email_enabled", True), ("mailer_autoconfirm", False),
                          ("disable_signup", False)):
        if config[name] != desired:
            patch[name] = desired
    return patch


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--apply", action="store_true", help="添加客户端返回地址并启用需要验证的邮箱注册登录")
    modes.add_argument("--verify-returns", action="store_true", help="向公开 Auth 接口模拟拒绝授权以核对实际返回地址")
    args = parser.parse_args(argv)
    if args.verify_returns:
        passed = True
        for label, url in zip(("本机回环", "Android 自定义地址"), RETURNS):
            try:
                ok = check_return(url)
            except (OSError, HTTPException, ValueError):
                ok = False
            print(f"{label} {'已验证拒绝授权后的返回路径' if ok else '回跳未通过，请核对地址白名单和网络'}")
            passed &= ok
        return 0 if passed else 1
    token = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
    if not token or not token.isascii() or not token.isprintable():
        print("缺少 SUPABASE_ACCESS_TOKEN 管理凭据。", file=sys.stderr)
        return 2
    try:
        patch = changes(auth_config(token))
        if patch:
            print(f"{PROJECT} 待更新字段：" + ", ".join(patch))
            if not args.apply:
                print("只读检查完成，未修改项目。")
                return 0
            auth_config(token, patch)
            if changes(auth_config(token)):
                print("提交后配置尚未生效，请重新检查。", file=sys.stderr)
                return 1
    except HTTPError as err:
        print(f"管理接口请求失败（HTTP {err.code}）。", file=sys.stderr)
        return 1
    except (OSError, HTTPException, ValueError):
        print("未能确认 GitHub 已开启及返回地址配置，请检查项目权限和网络。", file=sys.stderr)
        return 1
    print(f"{PROJECT} 已确认 GitHub 开启、邮箱注册启用并要求验证、桌面和移动端返回地址已登记。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
