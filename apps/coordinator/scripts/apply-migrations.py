"""Apply the coordinator migrations to an existing OnAgents Supabase project."""

import os
from pathlib import Path
import subprocess
from urllib.parse import parse_qsl, unquote, urlsplit

ROOT = Path(__file__).resolve().parents[3]
MIGRATIONS = ROOT / "supabase/migrations"


def apply() -> None:
    env = os.environ.copy()
    uri = urlsplit(env.pop("SUPABASE_DB_URL", ""))
    if uri.scheme not in ("postgres", "postgresql") or not uri.hostname or not uri.path.strip("/"):
        raise SystemExit("Set SUPABASE_DB_URL to the intended PostgreSQL database URI.")
    if uri.fragment or any(name.lower() in {"password", "sslpassword", "passfile"}
                           for name, _ in parse_qsl(uri.query)):
        raise SystemExit("Use a percent-encoded password in the URI authority or set PGPASSWORD.")
    if uri.password is not None:
        env["PGPASSWORD"] = unquote(uri.password)
    host = uri.netloc.rsplit("@", 1)[-1]
    if uri.username:
        host = uri.username + "@" + host
    public = uri._replace(netloc=host).geturl()
    args = ["psql", "-X", "--no-password", "--single-transaction", "-v", "ON_ERROR_STOP=1", "-d", public]
    for number in range(3, 10):
        matches = list(MIGRATIONS.glob(f"20261229{number:04}00_*.sql"))
        if len(matches) != 1:
            raise SystemExit(f"Missing or ambiguous coordinator migration {number}.")
        args.extend(["-f", str(matches[0])])
    args.extend(["-f", str(MIGRATIONS / "20261231001100_archive_recovery.sql")])
    args.extend(["-f", str(MIGRATIONS / "20261231001200_remove_account_device.sql")])
    args.extend(["-f", str(MIGRATIONS / "20270101000100_email_sessions.sql")])
    args.extend(["-f", str(MIGRATIONS / "20270101000200_apple_sessions.sql")])
    args.extend(["-f", str(MIGRATIONS / "20270101000300_private_signal_notifications.sql")])
    args.extend(["-f", str(MIGRATIONS / "20270101000400_hide_expired_pairing_invites.sql")])
    args.extend(["-f", str(MIGRATIONS / "20270101000500_iroh_device_keys.sql")])
    subprocess.run(args, env=env, check=True)


if __name__ == "__main__":
    apply()
