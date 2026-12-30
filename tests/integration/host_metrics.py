"""Read aggregate counters only from children of the disposable Linux fixture."""
from contextlib import closing
from pathlib import Path
import sqlite3
from subprocess import Popen


def sample(process: Popen, home: Path) -> dict[str, int]:
    if process.poll() is not None:
        raise RuntimeError("fixture Host stopped")
    proc = Path("/proc") / str(process.pid)
    status = (proc / "status").read_text().splitlines()

    def counter(key: str) -> int:
        return next(int(row.split()[1]) for row in status if row.startswith(key + ":"))

    descriptors, sockets = 0, 0
    for handle in (proc / "fd").iterdir():
        try:
            destination = str(handle.readlink())
        except FileNotFoundError:
            continue  # IPC can legitimately close between listdir and readlink.
        descriptors += 1
        sockets += int(destination.startswith("socket:["))
    db = home / ".local/share/onagents/conversations.sqlite3"
    with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True, timeout=3)) as conn:
        result = conn.execute("""
            SELECT (SELECT COUNT(*) FROM chat_waiting),
                   (SELECT COUNT(*) FROM chat_outbox),
                   COUNT(*) FILTER(WHERE state IN ('queued','interrupted','running')),
                   COUNT(*) FILTER(WHERE body<>'' OR answer IS NOT NULL)
              FROM chat_incoming
        """).fetchone()
    return {
        "rss_kib": counter("VmRSS"), "threads": counter("Threads"),
        "fds": descriptors, "sockets": sockets,
        "waiting": result[0], "outbox": result[1], "incoming": result[2],
        "retained": result[3],
    }
