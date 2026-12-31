"""Run under Linux or macOS: python3 -B -m unittest discover -s tests/integration -p test_host_metrics.py."""
from contextlib import closing
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

from host_metrics import sample


@unittest.skipUnless(sys.platform in ("darwin", "linux"), "desktop Host fixture")
class HostMetricsTest(unittest.TestCase):
    def test_counts_only_child_sockets_and_pending_rows(self):
        # No live account, local workspace or system-wide process listing.
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            db = home / ".local/share/onagents/conversations.sqlite3"
            db.parent.mkdir(parents=True)
            with closing(sqlite3.connect(db)) as connection:
                connection.executescript("""
                    CREATE TABLE chat_waiting(id INTEGER);
                    CREATE TABLE chat_outbox(id INTEGER);
                    CREATE TABLE chat_incoming(state TEXT,body TEXT,answer TEXT);
                    INSERT INTO chat_waiting VALUES(1);
                    INSERT INTO chat_outbox VALUES(1),(2);
                    INSERT INTO chat_incoming VALUES('queued','local',NULL),
                        ('running','',NULL),('interrupted','',NULL),('shared','','local');
                """)
            script = """
import socket
handles = socket.socketpair()
print("ready", flush=True)
input()
"""
            with subprocess.Popen(
                [sys.executable, "-B", "-c", script], cwd=tmp, stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, text=True,
            ) as child:
                self.assertEqual(child.stdout.readline(), "ready\n")
                m = sample(child, home)
                self.assertEqual(m["sockets"], 2)
                self.assertGreaterEqual(m["fds"], 5)
                self.assertGreater(m["rss_kib"], 0)
                self.assertGreaterEqual(m["threads"], 1)
                self.assertEqual((m["waiting"], m["outbox"], m["incoming"], m["retained"]),
                                 (1, 2, 3, 2))
                child.communicate("\n", timeout=5)
                with self.assertRaises(RuntimeError):
                    sample(child, home)
