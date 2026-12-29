-- Supabase account directory, pairing invitations and NAT hole-punch signaling.
-- Uses Supabase built-ins: auth.users, auth.uid(), anon and authenticated roles.
-- Apply through the Supabase SQL editor, CLI (`supabase db push`) or migrations API.

create table if not exists public.devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  platform text not null check (char_length(platform) between 1 and 32),
  cert_sha256 text not null check (cert_sha256 ~ '^[0-9a-f]{64}$'),
  endpoints jsonb not null default '[]'::jsonb,
  space_id text not null default '' check (space_id = '' or space_id ~ '^[0-9a-f]{32}$'),
  last_seen_at bigint not null default (extract(epoch from now()))::bigint,
  revoked_at bigint,
  created_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, cert_sha256)
);

create table if not exists public.pairing_invites (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  manager_host_id text not null check (manager_host_id ~ '^[0-9a-f]{64}$'),
  space_id text not null check (space_id ~ '^[0-9a-f]{32}$'),
  code text not null check (char_length(code) between 16 and 4096),
  expires_at bigint not null,
  consumed_at bigint,
  created_at bigint not null default (extract(epoch from now()))::bigint
);

create table if not exists public.punch_signals (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  from_cert text not null check (from_cert ~ '^[0-9a-f]{64}$'),
  to_cert text not null check (to_cert ~ '^[0-9a-f]{64}$'),
  kind text not null check (char_length(kind) between 1 and 32),
  body jsonb not null,
  created_at bigint not null default (extract(epoch from now()))::bigint,
  expires_at bigint not null
);

create index if not exists devices_user_active_idx on public.devices (user_id) where revoked_at is null;
create index if not exists pairing_invites_active_idx on public.pairing_invites (user_id, expires_at) where consumed_at is null;
create index if not exists punch_signals_target_idx on public.punch_signals (user_id, to_cert, expires_at);

alter table public.devices enable row level security;
alter table public.pairing_invites enable row level security;
alter table public.punch_signals enable row level security;

revoke all on public.devices from anon;
revoke all on public.pairing_invites from anon;
revoke all on public.punch_signals from anon;

grant select, insert, update, delete on public.devices to authenticated;
grant select, insert, update, delete on public.pairing_invites to authenticated;
grant select, insert, delete on public.punch_signals to authenticated;
grant usage on sequence public.punch_signals_id_seq to authenticated;

-- A user owns the rows where user_id matches auth.uid(). user_id defaults to
-- auth.uid() on insert and policies reject supplying another user's id.

drop policy if exists devices_select_own on public.devices;
create policy devices_select_own on public.devices
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists devices_insert_own on public.devices;
create policy devices_insert_own on public.devices
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists devices_update_own on public.devices;
create policy devices_update_own on public.devices
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists devices_delete_own on public.devices;
create policy devices_delete_own on public.devices
  for delete to authenticated using (auth.uid() = user_id);

drop policy if exists invites_select_own on public.pairing_invites;
create policy invites_select_own on public.pairing_invites
  for select to authenticated using (auth.uid() = user_id);

-- Only publish an invitation whose manager_host_id is a device already
-- registered under this same account.
drop policy if exists invites_insert_own on public.pairing_invites;
create policy invites_insert_own on public.pairing_invites
  for insert to authenticated with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.devices d
      where d.user_id = auth.uid() and d.cert_sha256 = manager_host_id
    )
  );

drop policy if exists invites_update_own on public.pairing_invites;
create policy invites_update_own on public.pairing_invites
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists invites_delete_own on public.pairing_invites;
create policy invites_delete_own on public.pairing_invites
  for delete to authenticated using (auth.uid() = user_id);

drop policy if exists signals_select_own on public.punch_signals;
create policy signals_select_own on public.punch_signals
  for select to authenticated using (auth.uid() = user_id);

-- Both endpoints of a signal must belong to this account's registered devices:
-- a session cannot spoof another device's from_cert or probe arbitrary certs.
drop policy if exists signals_insert_own on public.punch_signals;
create policy signals_insert_own on public.punch_signals
  for insert to authenticated with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.devices d
      where d.user_id = auth.uid() and d.cert_sha256 = from_cert
    )
    and exists (
      select 1 from public.devices d
      where d.user_id = auth.uid() and d.cert_sha256 = to_cert
    )
  );

-- Signal bodies are immutable; consume by deleting. RLS keeps users isolated.
drop policy if exists signals_delete_own on public.punch_signals;
create policy signals_delete_own on public.punch_signals
  for delete to authenticated using (auth.uid() = user_id);

-- Agent ownership under User -> Device -> Agent. Each Agent maps to an
-- independent workspace directory on its owning Host device.
create table if not exists public.agents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  device_id uuid not null references public.devices(id) on delete cascade,
  agent_key text not null check (agent_key ~ '^[A-Za-z0-9_-]{1,64}$'),
  name text not null check (char_length(name) between 1 and 80),
  workspace_id text not null default 'default' check (workspace_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  created_at bigint not null default (extract(epoch from now()))::bigint,
  unique (device_id, agent_key)
);

create index if not exists agents_device_idx on public.agents (device_id);

alter table public.agents enable row level security;
revoke all on public.agents from anon;
grant select, insert, update, delete on public.agents to authenticated;

drop policy if exists agents_select_own on public.agents;
create policy agents_select_own on public.agents
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists agents_insert_own on public.agents;
create policy agents_insert_own on public.agents
  for insert to authenticated with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.devices d
      where d.id = device_id and d.user_id = auth.uid()
    )
  );

drop policy if exists agents_update_own on public.agents;
create policy agents_update_own on public.agents
  for update to authenticated using (auth.uid() = user_id)
  with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.devices d
      where d.id = device_id and d.user_id = auth.uid()
    )
  );

drop policy if exists agents_delete_own on public.agents;
create policy agents_delete_own on public.agents
  for delete to authenticated using (auth.uid() = user_id);
