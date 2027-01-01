#!/usr/bin/env python3
"""Plan or apply the existing OnAgents project's account migrations and coordinator update.

The Cloud HTTP secret is used only at api.supabase.com. Database credentials,
user sessions and service-role keys are neither needed nor read.
"""
from __future__ import annotations

import argparse
import hashlib
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import secrets
import sys
from time import sleep
from urllib.error import HTTPError
from urllib.request import build_opener, Request

from configure_github_auth import PROJECT, RETURNS, changes, check_return
from supabase_login import NoRedirect, auth_ready, project, request_json

ROOT = Path(__file__).resolve().parents[1]
API = f"https://api.supabase.com/v1/projects/{PROJECT}"
PUBLIC = f"https://{PROJECT}.supabase.co"
PROBE = Path(__file__).with_name("supabase_rollout.sql").read_text()
SQL = ROOT / "supabase/migrations"
BACKUP = SQL / "20261231001100_archive_recovery.sql"
REMOVE = SQL / "20261231001200_remove_account_device.sql"
EMAIL = SQL / "20270101000100_email_sessions.sql"
APPLE = SQL / "20270101000200_apple_sessions.sql"
SIGNAL = SQL / "20270101000300_private_signal_notifications.sql"
INVITE_EXPIRY = SQL / "20270101000400_hide_expired_pairing_invites.sql"
IROH = SQL / "20270101000500_iroh_device_keys.sql"
MIGRATIONS = sorted(SQL.glob("20261229000[6-9]00_*.sql")) + [BACKUP, REMOVE, EMAIL, APPLE, SIGNAL, INVITE_EXPIRY, IROH]
FUNCTION = ROOT / "supabase/functions/coordinator"
# The original SQL Editor deployment used different spacing around INSERT
# column lists. Its body was compared with 0004 before adding this exact hash.
SPLIT_SWEEP = "96dc1f42ac4a5eabd184452efe1882c956020a8e8ba035bd3bb738a1ab7a92fe"


class Stop(Exception):
    """Only messages constructed locally may be displayed to the operator."""


def function_hash(migration: Path, function: str, schema: str = "public") -> str:
    sql = migration.read_text().split(f"function {schema}.{function}(", 1)[1]
    return hashlib.sha256(sql.split("as $$", 1)[1].split("$$;", 1)[0].encode()).hexdigest()


def plan(row: dict, history: list[dict]) -> list[Path]:
    """Use catalog state as well as history. Never edit the remote ledger."""
    if len(MIGRATIONS) != 11 or not all(row[k] is True for k in ("base_rls", "rpc_grants", "relay")):
        raise Stop("基础表、RLS、服务权限或 0005 结构未通过，请先核对。")
    if row["realtime_available"] is not True:
        raise Stop("请先启用 Supabase Realtime 并核对消息表权限与 RLS。")
    sweep = "coordinator_sweep_expired"
    old = ROOT / "supabase/migrations/20261229000400_global_coordinator.sql"
    old_policy = "(auth.uid() = user_id)"
    new_policy = "((auth.uid() = user_id) AND (revoked_at IS NULL))"
    # 0011 and the email and Apple migrations replace the original restrictive predicate.
    predicate = row["github_hash"]
    original_predicate = function_hash(MIGRATIONS[1], "onagents_github_session")
    backup_predicate = function_hash(BACKUP, "onagents_github_session")
    email_predicate = function_hash(EMAIL, "onagents_github_session")
    apple_predicate = function_hash(APPLE, "onagents_github_session")
    # Each pair means (intact previous state, intact target state).
    states = [
        (row["sweep_hash"] in (function_hash(old, sweep), SPLIT_SWEEP) and row["device_policy"] == old_policy,
         row["sweep_hash"] == function_hash(MIGRATIONS[0], sweep) and row["device_policy"] == new_policy),
        (row["github_count"] == 0 and row["github_hash"] is None,
         row["github_policies"] and row["github_grants"]
         and predicate in (original_predicate, backup_predicate, email_predicate, apple_predicate)),
        (row["activity_count"] == 0, row["activity_ready"]),
        (row["copy_absent"], row["copy_ready"]
         and row["copy_hash"] == function_hash(MIGRATIONS[3], "onagents_task_copies")
         and row["guard_hash"] == function_hash(MIGRATIONS[3], "guard_copy", "onagents_task_private")),
        (row["backup_absent"] and predicate in (None, original_predicate),
         row["backup_hash"] == function_hash(BACKUP, "onagents_backup_session_active")
         and predicate in (backup_predicate, email_predicate, apple_predicate)),
        (row["remove_absent"], row["remove_hash"] == function_hash(REMOVE, "remove_account_device")),
        (row["email_absent"] and predicate not in (email_predicate, apple_predicate),
         row["email_hash"] == function_hash(EMAIL, "onagents_email_confirmed")
         and predicate in (email_predicate, apple_predicate)),
        (predicate != apple_predicate, predicate == apple_predicate),
        (row["signal_absent"], row["signal_ready"]
         and row["notify_hash"] == function_hash(SIGNAL, "onagents_notify_signal")
         and row["ready_hash"] == function_hash(SIGNAL, "onagents_signal_ready")),
        (row["invite_expiry_absent"], row["invite_expiry_ready"]),
        (row["iroh_absent"], row["iroh_ready"]
         and row["iroh_hash"] == function_hash(IROH, "onagents_iroh_guard")),
    ]
    pending = []
    for path, (original, installed) in zip(MIGRATIONS, states):
        version, name = path.stem.split("_", 1)
        recorded = any(item["version"] == version or item.get("name") in (name, path.stem)
                       for item in history)
        if installed is True:
            # The standalone legacy-client fix depends only on the base invites table.
            if pending and path != INVITE_EXPIRY:
                raise Stop("云端存在未按顺序完成的变更，请先核对。")
        elif original and not recorded:
            pending.append(path)
        else:
            raise Stop(f"{version} 历史或结构不一致，未自动修复或重放。")
    return pending


def bundle() -> tuple[str, dict[str, bytes]]:
    """Verify the exact upload in memory, including generated version and mirror."""
    source = ROOT / "apps/coordinator/src"
    modules = {p.name: p.read_bytes() for p in sorted(FUNCTION.glob("*.ts"))}
    if modules != {p.name: p.read_bytes() for p in source.glob("*.ts")} or "index.ts" not in modules:
        raise Stop("函数镜像与源文件不一致，请先在 apps/coordinator 运行 npm run sync。")
    digest = hashlib.sha256()
    for name, data in modules.items():
        if not re.fullmatch(r"[a-zA-Z0-9_-]+\.ts", name):
            raise Stop("函数文件名不符合上传规范。")
        if name != "release.ts":
            digest.update(name.encode() + b"\0" + data + b"\0")
    build = digest.hexdigest()
    expected = f"// Generated by npm run sync. Do not edit.\nexport const coordinatorBuild = '{build}';\n"
    if modules.get("release.ts") != expected.encode():
        raise Stop("版本标识失效，请先在 apps/coordinator 运行 npm run sync。")
    return build, modules


def multipart(modules: dict[str, bytes]) -> tuple[str, bytes]:
    boundary = secrets.token_hex(24)
    metadata = {"name": "coordinator", "verify_jwt": False, "entrypoint_path": "index.ts"}
    parts = [b'Content-Disposition: form-data; name="metadata"\r\nContent-Type: application/json\r\n\r\n'
             + json.dumps(metadata).encode()]
    for name, content in modules.items():
        parts.append(f'Content-Disposition: form-data; name="file"; filename="{name}"\r\n'
                     'Content-Type: application/typescript\r\n\r\n'.encode() + content)
    marker = b"--" + boundary.encode()
    return (f"multipart/form-data; boundary={boundary}",
            b"".join(marker + b"\r\n" + part + b"\r\n" for part in parts) + marker + b"--\r\n")


class Admin:
    def __init__(self, token: str):
        self.token = token
        self.client = build_opener(NoRedirect)

    def call(self, path: str, data=None, *, method=None, key=None):
        headers = {"Authorization": f"Bearer {self.token}", "Accept": "application/json"}
        if key:
            headers["Idempotency-Key"] = key
        if isinstance(data, tuple):
            headers["Content-Type"], data = data
        elif data is not None:
            headers["Content-Type"] = "application/json"
            data = json.dumps(data).encode()
        req = Request(API + path, data=data, method=method, headers=headers)
        try:
            with self.client.open(req, timeout=75) as response:
                body = response.read()
                return json.loads(body) if body else None
        except HTTPError as error:
            error.close()
            raise Stop(f"{path} 请求失败（HTTP {error.code}）。") from None

    def pending(self):
        history = self.call("/database/migrations")
        rows = self.call("/database/query/read-only", {"query": PROBE, "disable_statement_timeout": False})
        if not isinstance(history, list) or not isinstance(rows, list) or len(rows) != 1:
            raise Stop("无法辨识项目的迁移记录或数据库结构。")
        print(f"云端迁移记录 {len(history)} 条。")
        return plan(rows[0], history)


def health(key: str) -> str | None:
    result = request_json(f"{PUBLIC}/functions/v1/coordinator/health", key)
    if result.get("ok") is not True or result.get("service") != "onagents-coordinator":
        raise Stop("协调器健康检查未通过。")
    return result.get("build")


def propagated(read) -> bool:
    """Poll only read endpoints after an acknowledged write. Never retry the write."""
    for pause in (0, 1, 2, 4, 8):
        if pause:
            sleep(pause)
        if read():
            return True
    return False


def snapshot_schema(admin: Admin, directory: Path) -> None:
    """Keep the pre-change DDL outside the checkout. No user rows or Auth secrets."""
    if directory.resolve().is_relative_to(ROOT):
        raise Stop("请使用仓库之外的私人备份目录。")
    # Preserve the functions and device policies replaced by these migrations.
    sql = """
        select pg_get_functiondef('public.coordinator_sweep_expired(integer)'::regprocedure) as sweep,
               pg_get_functiondef(to_regprocedure('public.onagents_github_session()')) as predicate,
               (select row_to_json(d) from pg_catalog.pg_policies d
                where d.schemaname = 'public' and d.tablename = 'devices'
                  and d.policyname = 'devices_delete_own') as delete_policy,
               p.qual, p.with_check, p.cmd, p.roles, p.permissive
        from pg_catalog.pg_policies p
        where p.schemaname = 'public' and p.tablename = 'devices'
          and p.policyname = 'devices_update_own'
    """
    objects = admin.call("/database/query/read-only", {"query": sql, "disable_statement_timeout": False})
    if len(objects) != 1 or not all(objects[0].get(k) for k in ("sweep", "qual", "with_check")):
        raise Stop("无法保存原有函数和设备策略。")
    data = {"project": PROJECT, "objects": objects, "migrations": admin.call("/database/migrations")}
    directory.mkdir(mode=0o700, parents=True, exist_ok=False)
    dest = directory / "schema.json"
    dest.write_text(json.dumps(data, ensure_ascii=False, indent=2))
    dest.chmod(0o600)
    if json.loads(dest.read_text()) != data:
        raise Stop("本次迁移的结构快照核对失败。")
    print("已保留原有函数、策略及迁移记录。此结构快照不含用户数据。")


def rollout(admin: Admin, key: str, apply: bool, snapshot_dir: Path | None = None) -> bool:
    build, modules = bundle()
    print(f"项目 {PROJECT}，目标协调器 {build[:12]}。")
    pending = admin.pending()
    backups = admin.call("/database/backups")
    completed = sum(b["status"] == "COMPLETED" for b in backups["backups"])
    pitr = backups["pitr_enabled"] is True
    print(f"可见的已完成备份 {completed} 份，连续恢复{'已开启' if pitr else '未开启'}。")
    fn = admin.call("/functions/coordinator")
    if fn["slug"] != "coordinator" or fn["status"] != "ACTIVE" or type(fn["version"]) is not int:
        raise Stop("未确认当前线上协调器处于活动状态。")
    deploy = health(key) != build or fn.get("verify_jwt") is not False
    patch = changes(admin.call("/config/auth"))
    settings = request_json(f"{PUBLIC}/auth/v1/settings", key)
    providers = settings["external"]
    if providers.get("github") is not True or any(
            v is True and k not in ("github", "email", "apple") for k, v in providers.items()):
        raise Stop("请启用 GitHub 并确保其他登录方式仅包含邮箱和 Apple。")
    print("待应用迁移", ", ".join(p.stem for p in pending) or "无")
    print(f"协调器 v{fn['version']}", "待更新" if deploy else "版本匹配")
    print("待调整登录字段", ", ".join(patch) or "无")
    if not apply:
        print("只读核对结束，未修改线上项目。")
        return not (pending or deploy or patch or not auth_ready(settings))

    if pending and snapshot_dir is not None:
        snapshot_schema(admin, snapshot_dir)
    elif pending and not (completed or pitr):
        raise Stop("没有可见的托管备份，请用 --snapshot-dir 保存本次变更的结构快照。")
    # Test GitHub provider routing before enabling additional sign-in methods.
    if "uri_allow_list" in patch:
        if changes(admin.call("/config/auth")) != patch:
            raise Stop("登录配置已变动，未更新白名单。请重新检查。")
        admin.call("/config/auth", {"uri_allow_list": patch["uri_allow_list"]}, method="PATCH")
    if not all(check_return(url) for url in RETURNS):
        raise Stop("请等待两条授权回调均生效后重试。")
    for i, path in enumerate(pending):
        if admin.pending() != pending[i:]:
            raise Stop("迁移计划已发生变化，请重新检查。")
        sql = path.read_text()
        admin.call("/database/migrations", {"query": sql, "name": path.stem.split("_", 1)[1]},
                   key="onagents-" + hashlib.sha256(sql.encode()).hexdigest())
        print("已提交", path.stem)
    if admin.pending():
        raise Stop("云端结构复核未通过，暂不发布函数。")
    if deploy:
        if admin.call("/functions/coordinator")["version"] != fn["version"]:
            raise Stop("线上函数版本已变动，请重新检查。")
        admin.call("/functions/deploy?slug=coordinator", multipart(modules))

    def function_ready():
        current = admin.call("/functions/coordinator")
        return (current["slug"] == "coordinator" and current["status"] == "ACTIVE"
                and current.get("verify_jwt") is False
                and (not deploy or current["version"] > fn["version"])
                and health(key) == build)

    if not propagated(function_ready):
        raise Stop("函数版本尚未确认，请先只读复核部署传播情况。")
    print(f"协调器 {build[:12]} 版本和健康检查通过。")
    if changes(admin.call("/config/auth")) != {k: v for k, v in patch.items() if k != "uri_allow_list"}:
        raise Stop("登录配置已变化，暂不调整邮箱登录。")
    patch.pop("uri_allow_list", None)
    if patch:
        admin.call("/config/auth", patch, method="PATCH")

    def login_ready():
        return (auth_ready(request_json(f"{PUBLIC}/auth/v1/settings", key))
                and not changes(admin.call("/config/auth")))

    if not propagated(login_ready):
        raise Stop("公开登录配置或管理配置尚未通过复核。")
    print("GitHub 登录、邮箱注册验证与两个回调地址通过配置核对。仍需实际收信和登录测试。")
    return True


def main(argv=None) -> int:
    cli = argparse.ArgumentParser(description=__doc__)
    mode = cli.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true", help="在预检通过后只提交尚未完成的更新")
    mode.add_argument("--verify", action="store_true", help="只读复核，存在待部署项时返回非零")
    cli.add_argument("--snapshot-dir", type=Path, help="在仓库外新建私有目录，保存变更前的函数、策略和迁移记录")
    args = cli.parse_args(argv)
    token = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
    if not token or not token.isascii() or not token.isprintable():
        print("当前环境未绑定 SUPABASE_ACCESS_TOKEN。", file=sys.stderr)
        return 2
    try:
        base, key = project(None, None)
        if base != PUBLIC or not key.startswith("sb_publishable_"):
            raise Stop("请核对本机 OnAgents 项目地址和公开发布密钥。")
        done = rollout(Admin(token), key, args.apply, args.snapshot_dir)
        if args.verify and done:
            if not all(check_return(url) for url in RETURNS):
                raise Stop("授权回调未通过拒绝授权路径检查。")
            print("桌面端和 Android 均通过拒绝授权回调检查。")
        return int(args.verify and not done)
    except Stop as error:
        print(error, file=sys.stderr)
    except (HTTPException, OSError, ValueError, KeyError, IndexError, TypeError):
        # Management error bodies can contain secrets or SQL. Never log them.
        print("网络请求或响应格式异常。请先只读复核，再决定是否重试。", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
