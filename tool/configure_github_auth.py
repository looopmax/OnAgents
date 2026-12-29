#!/usr/bin/env python3
"""Inspect or apply only the OnAgents cloud project's GitHub sign-in settings."""
from __future__ import annotations

import argparse
from http.client import HTTPException
import json
import os
import sys
from urllib.error import HTTPError
from urllib.request import build_opener, Request

from supabase_login import NoRedirect

PROJECT = "ayfuibribjgawvkhyxpj"
AUTH = f"https://api.supabase.com/v1/projects/{PROJECT}/config/auth"
RETURNS = (
    "http://127.0.0.1:53682/auth/callback",
    "dev.looopmax.onagents://auth/callback",
)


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
    if type(config.get("external_email_enabled")) is not bool or "uri_allow_list" not in config:
        raise ValueError("无法确认现有邮箱及返回地址设置，未改动配置。")
    original = config["uri_allow_list"]
    if original is not None and not isinstance(original, str):
        raise ValueError("无法确认返回地址格式，未改动配置。")
    urls = [s.strip() for s in (original or "").split(",") if s.strip()]
    missing = [url for url in RETURNS if url not in urls]
    patch = {}
    if missing:
        patch["uri_allow_list"] = ",".join(urls + missing)
    if config["external_email_enabled"]:
        patch["external_email_enabled"] = False
    return patch


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="添加客户端返回地址并关闭邮箱登录")
    args = parser.parse_args(argv)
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
    print(f"{PROJECT} 已确认 GitHub 开启、邮箱关闭、桌面和移动端返回地址已登记。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
