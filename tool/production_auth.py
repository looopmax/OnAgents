#!/usr/bin/env python3
"""Check the OnAgents production login configuration. Use --live before publishing."""
import argparse
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import sys
from time import sleep
from urllib.error import HTTPError

from client_config import validate_config
from configure_github_auth import PROJECT
from supabase_login import auth_ready, request_json

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "apps/client/production-auth.json"
DART = ROOT / "packages/platform/lib/src/auth/supabase.dart"
RELEASE = ROOT / "apps/coordinator/src/release.ts"
BASE = f"https://{PROJECT}.supabase.co"


class CheckFailed(Exception):
    """Only fixed, non-sensitive messages may reach the console."""


def public_read(endpoint, key):
    for attempt in range(3):
        try:
            return request_json(BASE + endpoint, key)
        except HTTPError as exc:
            exc.close()
            if exc.code not in (408, 429, 500, 502, 503, 504):
                raise CheckFailed(f"Production endpoint rejected request (HTTP {exc.code}).") from None
        except (OSError, HTTPException):
            pass
        if attempt < 2:
            sleep(2 ** attempt)
    raise CheckFailed("Production endpoint unavailable after three attempts.")


def check(config, live):
    values = json.loads(validate_config(config).read_text(encoding="utf-8"))
    key = values["anon_key"]
    defaults = re.findall(
        r"^\s*static final _defaultProject\s*=\s*AuthProject\(\s*'([^']+)'\s*,\s*'([^']+)'\s*,?\s*\);",
        DART.read_text(encoding="utf-8"), re.M,
    )
    if values["supabase_url"] != BASE or defaults != [(BASE, key)]:
        raise CheckFailed("Production project or Dart default credentials do not match OnAgents.")
    if not live:
        return "OnAgents production project and Dart defaults match (offline)."
    build = re.search(r"^export const coordinatorBuild = '([0-9a-f]{64})';$",
                      RELEASE.read_text(encoding="utf-8"), re.M)
    if not build:
        raise CheckFailed("Local coordinator release identifier is invalid.")
    settings = public_read("/auth/v1/settings", key)
    if not auth_ready(settings) or settings["external"].get("apple") is not True:
        raise CheckFailed("Expected GitHub, Apple and email sign-up with email confirmation required.")
    health = public_read("/functions/v1/coordinator/health", key)
    if health.get("ok") is not True or health.get("service") != "onagents-coordinator":
        raise CheckFailed("Production coordinator health check failed.")
    if health.get("build") != build[1]:
        raise CheckFailed("Production coordinator does not match the local release.")
    return f"OnAgents GitHub, Apple and verified email settings OK. Coordinator {build[1][:12]} healthy."


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=CONFIG)
    parser.add_argument("--live", action="store_true")
    args = parser.parse_args(argv)
    try:
        summary = check(args.config, args.live)
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as out:
                print(summary, file=out)
        print(summary)
        return 0
    except CheckFailed as exc:
        print(str(exc), file=sys.stderr)
    except (OSError, ValueError, KeyError, TypeError):
        print("Invalid production configuration or service response.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
