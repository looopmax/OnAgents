"""Run python3.12 tool/test_pairing_cleanup.py against an isolated PostgreSQL cluster."""
from pathlib import Path
import unittest

from test_supabase_rls import Cluster, MIGRATIONS, USER_A, CERT_A1, SPACE


class PairingCleanup(unittest.TestCase):
    def test_expired_only_and_idempotent(self):
        db = Cluster()
        self.addCleanup(db.stop)
        db.start()
        db.bootstrap()
        for migration in MIGRATIONS:
            db.psql(Path(migration).read_text())
        job = Path(__file__).with_name("schedule_pairing_cleanup.sql").read_text()
        sql = job.split("$cleanup$")[1]
        result = db.psql(f"""
            begin;
            insert into auth.users(id) values ('{USER_A}');
            insert into public.devices(user_id,name,platform,cert_sha256)
            values ('{USER_A}', 'a', 'macos', '{CERT_A1}'), ('{USER_A}', 'b', 'macos', repeat('b',64));
            insert into public.pairing_invites(user_id,manager_host_id,space_id,code,expires_at)
            select '{USER_A}', '{CERT_A1}', '{SPACE}', repeat('a',20),
              floor(extract(epoch from now()))::bigint + delta from generate_series(-1,1) delta;
            insert into public.punch_signals(user_id,from_cert,to_cert,kind,body,expires_at)
            select '{USER_A}', '{CERT_A1}', repeat('b',64), 'offer', '{{}}',
              floor(extract(epoch from now()))::bigint + delta from generate_series(-1,1) delta;
            {sql}
            {sql}
            select (select count(*) from public.pairing_invites where expires_at > extract(epoch from now())),
                   (select count(*) from public.punch_signals where expires_at > extract(epoch from now()));
            rollback;
        """)
        self.assertEqual([s for s in result.stdout.splitlines() if '|' in s], ['2|2','0|0','1|1'])


if __name__ == '__main__':
    unittest.main()
