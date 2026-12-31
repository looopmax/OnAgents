"""Read aggregate counters only from children of the disposable desktop fixture."""
from contextlib import closing
from pathlib import Path
import sqlite3
import sys
from subprocess import Popen


def _linux(pid: int) -> dict[str, int]:
    proc = Path("/proc") / str(pid)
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
    return {
        "rss_kib": counter("VmRSS"), "threads": counter("Threads"),
        "fds": descriptors, "sockets": sockets,
    }


def _darwin(pid: int) -> dict[str, int]:
    # sys/proc_info.h: proc_pidinfo returns a byte count. Ask only for
    # numerical task and descriptor summaries, never paths or peer addresses.
    import ctypes as c

    class Task(c.Structure):
        _fields_ = [
            ("virtual", c.c_uint64), ("resident", c.c_uint64),
            ("times", c.c_uint64 * 4), ("counters", c.c_int32 * 9),
            ("threads", c.c_int32), ("running", c.c_int32), ("priority", c.c_int32),
        ]

    class Descriptor(c.Structure):
        _fields_ = [("fd", c.c_int32), ("kind", c.c_uint32)]

    list_fds, task_info, socket_kind = 1, 4, 2
    query = c.CDLL("/usr/lib/libproc.dylib", use_errno=True).proc_pidinfo
    query.argtypes = [c.c_int, c.c_int, c.c_uint64, c.c_void_p, c.c_int]
    query.restype = c.c_int

    def read(kind, buffer=None):
        size = query(pid, kind, 0, c.byref(buffer) if buffer is not None else None,
                     c.sizeof(buffer) if buffer is not None else 0)
        if size <= 0:
            raise OSError(c.get_errno(), "Cannot sample fixture Host")
        return size

    task = Task()
    if read(task_info, task) != c.sizeof(task):
        raise RuntimeError("Incomplete task counters")
    # Leave headroom for transient descriptors between sizing and reading.
    for _ in range(3):
        handles = (Descriptor * (read(list_fds) // c.sizeof(Descriptor) + 32))()
        used = read(list_fds, handles)
        if used < c.sizeof(handles) and used % c.sizeof(Descriptor) == 0:
            count = used // c.sizeof(Descriptor)
            return {
                "rss_kib": task.resident // 1024, "threads": task.threads,
                "fds": count, "sockets": sum(h.kind == socket_kind for h in handles[:count]),
            }
    raise RuntimeError("Incomplete descriptor counters")


def sample(process: Popen, home: Path) -> dict[str, int]:
    if process.poll() is not None:
        raise RuntimeError("fixture Host stopped")
    metrics = (_darwin if sys.platform == "darwin" else _linux)(process.pid)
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
        **metrics,
        "waiting": result[0], "outbox": result[1], "incoming": result[2],
        "retained": result[3],
    }
