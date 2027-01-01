"""Offline check for the legacy invite query. Run with python3 tool/test_invite_expiry.py."""
from pathlib import Path
import unittest

from test_supabase_rls import CERT_A1, Cluster, MIGRATIONS, SPACE, USER_A, USER_B, lines


class InviteExpiry(unittest.TestCase):
    def test_old_client_filters_at_second_boundary_without_deleting_rows(self):
        db = Cluster()
        self.addCleanup(db.stop)
        db.start()
        db.bootstrap()
        expiry = next(i for i, path in enumerate(MIGRATIONS) if path.endswith("_hide_expired_pairing_invites.sql"))
        for migration in MIGRATIONS[:expiry]:
            db.psql(Path(migration).read_text())
        db.psql(f"""
            insert into auth.users(id) values ('{USER_A}'), ('{USER_B}');
            grant select on public.pairing_invites to service_role;
            insert into public.devices(user_id,name,platform,cert_sha256)
                values ('{USER_A}', 'desktop', 'macos', '{CERT_A1}');
        """)
        # Freeze now() across setup, migration and all three roles. One second
        # remaining must stay visible even when the fractional part exceeds .5.
        legacy = "select code from public.pairing_invites where consumed_at is null order by code;"
        migration = Path(MIGRATIONS[expiry]).read_text()
        result = db.psql(f"""
            begin;
            insert into public.pairing_invites(user_id,manager_host_id,space_id,code,expires_at)
            select '{USER_A}', '{CERT_A1}', '{SPACE}', 'legacy-invite-' || suffix,
                   floor(extract(epoch from now()))::bigint + delta
            from (values ('01', -1), ('02', 0), ('03', 1)) as fixture(suffix, delta);
            {migration}
            {migration}
            {db.role_sql('authenticated', USER_A, legacy).removeprefix('BEGIN;')}
            reset role;
            {db.role_sql('authenticated', USER_B, "select count(*) from public.pairing_invites;").removeprefix('BEGIN;')}
            reset role;
            set local role service_role;
            {legacy}
            commit;
        """)
        self.assertEqual(lines(result), [
            "legacy-invite-03", "0", "legacy-invite-01", "legacy-invite-02", "legacy-invite-03",
        ])


if __name__ == "__main__":
    unittest.main()
