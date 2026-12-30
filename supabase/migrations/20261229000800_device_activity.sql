-- An advisory signal from a Host, scoped by the existing devices policies.
-- Old senders omit both fields. Only a matching last_seen_at can make a
-- report current. Adding columns does not change grants or create new routes.
alter table public.devices
  add column if not exists activity text not null default 'unknown'
    check (activity in ('unknown', 'idle', 'busy', 'suspending')),
  add column if not exists activity_at bigint not null default 0
    check (activity_at >= 0);
