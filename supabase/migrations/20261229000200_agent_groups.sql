-- Agent groups, ownership FKs via device uuid, group events, tasks and artifacts.
-- Aligned with docs/architecture.md and docs/protocol.md. Apply after
-- 20261229000100_supabase_account_punch.sql. Idempotent.

-- 1. Public profiles (auth.users is not exposed through PostgREST).
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 80),
  created_at bigint not null default (extract(epoch from now()))::bigint,
  updated_at bigint not null default (extract(epoch from now()))::bigint
);

alter table public.profiles enable row level security;
revoke all on public.profiles from anon;
grant select, insert, update on public.profiles to authenticated;

drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select to authenticated using (auth.uid() = id);
drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles
  for insert to authenticated with check (auth.uid() = id);
drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id) values (new.id) on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users for each row execute function public.handle_new_user();

insert into public.profiles (id) select id from auth.users on conflict (id) do nothing;

-- 2. Switch agents to a direct device_id uuid FK (cascading on device delete).
drop policy if exists agents_insert_own on public.agents;
drop policy if exists agents_update_own on public.agents;

alter table public.agents drop constraint if exists agents_user_id_device_cert_sha256_agent_key_key;
alter table public.agents add column if not exists device_id uuid;

do $$ begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'agents' and column_name = 'device_cert_sha256'
  ) then
    update public.agents a set device_id = d.id
    from public.devices d
    where a.device_id is null and d.user_id = a.user_id and d.cert_sha256 = a.device_cert_sha256;
    delete from public.agents where device_id is null;
    alter table public.agents drop column device_cert_sha256;
  end if;
end $$;

alter table public.agents alter column device_id set not null;
create index if not exists agents_device_idx on public.agents (device_id);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'agents_device_id_fkey' and conrelid = 'public.agents'::regclass) then
    alter table public.agents add constraint agents_device_id_fkey
      foreign key (device_id) references public.devices (id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'agents_device_id_agent_key_key' and conrelid = 'public.agents'::regclass) then
    alter table public.agents add constraint agents_device_id_agent_key_key unique (device_id, agent_key);
  end if;
end $$;

create policy agents_insert_own on public.agents
  for insert to authenticated with check (
    auth.uid() = user_id
    and exists (select 1 from public.devices d where d.id = device_id and d.user_id = auth.uid())
  );
create policy agents_update_own on public.agents
  for update to authenticated using (auth.uid() = user_id)
  with check (
    auth.uid() = user_id
    and exists (select 1 from public.devices d where d.id = device_id and d.user_id = auth.uid())
  );

-- Invite cleanup on manager device deletion (manager_host_id stays cert hex on wire).
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'pairing_invites_manager_fk' and conrelid = 'public.pairing_invites'::regclass) then
    alter table public.pairing_invites add constraint pairing_invites_manager_fk
      foreign key (user_id, manager_host_id)
      references public.devices (user_id, cert_sha256) on delete cascade;
  end if;
end $$;

-- 3. Groups. Coordinator is a registered device (uuid FK); first version uses
-- a single writer coordinator and monotonic membership_version.
create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  space_id text not null check (space_id ~ '^[0-9a-f]{32}$'),
  group_id text not null check (group_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  name text not null check (char_length(name) between 1 and 80),
  coordinator_device_id uuid not null references public.devices(id),
  lead_agent_id text check (lead_agent_id is null or lead_agent_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  membership_version bigint not null default 1 check (membership_version >= 1),
  revision bigint not null default 1 check (revision >= 1),
  created_at bigint not null default (extract(epoch from now()))::bigint,
  updated_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, group_id)
);

alter table public.groups enable row level security;
revoke all on public.groups from anon;
grant select, insert, update, delete on public.groups to authenticated;

drop policy if exists groups_select_own on public.groups;
create policy groups_select_own on public.groups
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists groups_insert_own on public.groups;
create policy groups_insert_own on public.groups
  for insert to authenticated with check (
    auth.uid() = user_id
    and exists (select 1 from public.devices d where d.id = coordinator_device_id and d.user_id = auth.uid())
  );
drop policy if exists groups_update_own on public.groups;
create policy groups_update_own on public.groups
  for update to authenticated using (auth.uid() = user_id) with check (
    auth.uid() = user_id
    and exists (select 1 from public.devices d where d.id = coordinator_device_id and d.user_id = auth.uid())
  );
drop policy if exists groups_delete_own on public.groups;
create policy groups_delete_own on public.groups
  for delete to authenticated using (auth.uid() = user_id);

-- 4. Group members. joined_seq is the group event seq from which this member
-- may read history; left_at marks removal without losing join order.
create table if not exists public.group_members (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  group_id text not null check (group_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  agent_id text not null check (agent_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  host_device_id uuid not null references public.devices(id) on delete cascade,
  duty text not null default 'member' check (char_length(duty) between 1 and 32),
  joined_seq bigint not null default 0 check (joined_seq >= 0),
  membership_version bigint not null default 1 check (membership_version >= 1),
  left_at bigint,
  created_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, group_id, agent_id),
  constraint group_members_group_fk foreign key (user_id, group_id)
    references public.groups (user_id, group_id) on delete cascade
);

create index if not exists group_members_host_idx on public.group_members (user_id, host_device_id) where left_at is null;

alter table public.group_members enable row level security;
revoke all on public.group_members from anon;
grant select, insert, update, delete on public.group_members to authenticated;

drop policy if exists group_members_select_own on public.group_members;
create policy group_members_select_own on public.group_members
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists group_members_insert_own on public.group_members;
create policy group_members_insert_own on public.group_members
  for insert to authenticated with check (
    auth.uid() = user_id
    and exists (select 1 from public.devices d where d.id = host_device_id and d.user_id = auth.uid())
  );
drop policy if exists group_members_update_own on public.group_members;
create policy group_members_update_own on public.group_members
  for update to authenticated using (auth.uid() = user_id) with check (
    auth.uid() = user_id
    and exists (select 1 from public.devices d where d.id = host_device_id and d.user_id = auth.uid())
  );
drop policy if exists group_members_delete_own on public.group_members;
create policy group_members_delete_own on public.group_members
  for delete to authenticated using (auth.uid() = user_id);

-- 5. Append-only group event log. Coordinator assigns monotonic seq; commands
-- are deduplicated by command_id and event_id. No UPDATE/DELETE privilege.
create table if not exists public.group_events (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  group_id text not null check (group_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  seq bigint not null check (seq >= 1),
  event_id text not null check (char_length(event_id) between 1 and 80),
  task_id text check (task_id is null or task_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  sender_kind text not null check (sender_kind in ('user', 'agent', 'system')),
  sender_id text not null check (char_length(sender_id) between 1 and 80),
  sender_device_id uuid references public.devices(id) on delete set null,
  kind text not null check (char_length(kind) between 1 and 40),
  reply_to text check (reply_to is null or char_length(reply_to) between 1 and 80),
  command_id text check (command_id is null or char_length(command_id) between 1 and 80),
  membership_version bigint not null default 1 check (membership_version >= 1),
  body jsonb not null default '{}'::jsonb,
  created_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, group_id, seq),
  unique (user_id, group_id, event_id),
  unique (user_id, group_id, command_id),
  constraint group_events_group_fk foreign key (user_id, group_id)
    references public.groups (user_id, group_id) on delete cascade
);

create index if not exists group_events_task_idx on public.group_events (user_id, group_id, task_id) where task_id is not null;

alter table public.group_events enable row level security;
revoke all on public.group_events from anon;
grant select, insert on public.group_events to authenticated;
grant usage on sequence public.group_events_id_seq to authenticated;

drop policy if exists group_events_select_own on public.group_events;
create policy group_events_select_own on public.group_events
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists group_events_insert_own on public.group_events;
create policy group_events_insert_own on public.group_events
  for insert to authenticated with check (
    auth.uid() = user_id
    and (sender_kind <> 'user' or sender_id = auth.uid()::text)
  );

-- 6. Group tasks with epoch/revision optimistic concurrency and cancellation.
create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  group_id text not null check (group_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  task_id text not null check (task_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  goal text not null check (char_length(goal) between 1 and 4000),
  acceptance text not null default '' check (char_length(acceptance) <= 4000),
  status text not null default 'queued' check (status in ('queued','running','waiting_grant','waiting_device','paused','awaiting_review','completed','cancelled','failed')),
  assignee_agent_id text check (assignee_agent_id is null or assignee_agent_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  membership_version bigint not null default 1 check (membership_version >= 1),
  epoch bigint not null default 1 check (epoch >= 1),
  revision bigint not null default 1 check (revision >= 1),
  created_at bigint not null default (extract(epoch from now()))::bigint,
  updated_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, group_id, task_id),
  constraint tasks_group_fk foreign key (user_id, group_id)
    references public.groups (user_id, group_id) on delete cascade
);

alter table public.tasks enable row level security;
revoke all on public.tasks from anon;
grant select, insert, update, delete on public.tasks to authenticated;

drop policy if exists tasks_select_own on public.tasks;
create policy tasks_select_own on public.tasks
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists tasks_insert_own on public.tasks;
create policy tasks_insert_own on public.tasks
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists tasks_update_own on public.tasks;
create policy tasks_update_own on public.tasks
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists tasks_delete_own on public.tasks;
create policy tasks_delete_own on public.tasks
  for delete to authenticated using (auth.uid() = user_id);

-- 7. Task steps deduplicated by (task_id, epoch, step_id, attempt).
create table if not exists public.task_steps (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  group_id text not null check (group_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  task_id text not null check (task_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  step_id text not null check (step_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  epoch bigint not null default 1 check (epoch >= 1),
  attempt integer not null default 1 check (attempt >= 1),
  assignee_agent_id text not null check (assignee_agent_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  depends_on jsonb not null default '[]'::jsonb,
  status text not null default 'pending' check (status in ('pending','assigned','running','submitted','completed','failed','cancelled')),
  deadline_at bigint,
  created_at bigint not null default (extract(epoch from now()))::bigint,
  updated_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, group_id, task_id, epoch, step_id, attempt),
  constraint task_steps_task_fk foreign key (user_id, group_id, task_id)
    references public.tasks (user_id, group_id, task_id) on delete cascade
);

alter table public.task_steps enable row level security;
revoke all on public.task_steps from anon;
grant select, insert, update, delete on public.task_steps to authenticated;

drop policy if exists task_steps_select_own on public.task_steps;
create policy task_steps_select_own on public.task_steps
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists task_steps_insert_own on public.task_steps;
create policy task_steps_insert_own on public.task_steps
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists task_steps_update_own on public.task_steps;
create policy task_steps_update_own on public.task_steps
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists task_steps_delete_own on public.task_steps;
create policy task_steps_delete_own on public.task_steps
  for delete to authenticated using (auth.uid() = user_id);

-- 8. Versioned group deliverables (raw files stay on the source device).
create table if not exists public.artifacts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  group_id text not null check (group_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  task_id text check (task_id is null or task_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  artifact_id text not null check (artifact_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  version integer not null check (version >= 1),
  parent_version integer,
  title text not null default '' check (char_length(title) <= 160),
  content_hash text not null default '' check (content_hash = '' or content_hash ~ '^[0-9a-f]{64}$'),
  uri text not null default '',
  citations jsonb not null default '[]'::jsonb,
  open_issues jsonb not null default '[]'::jsonb,
  status text not null default 'draft' check (status in ('draft','submitted','accepted','changes_requested')),
  created_at bigint not null default (extract(epoch from now()))::bigint,
  unique (user_id, group_id, artifact_id, version),
  constraint artifacts_group_fk foreign key (user_id, group_id)
    references public.groups (user_id, group_id) on delete cascade,
  constraint artifacts_task_fk foreign key (user_id, group_id, task_id)
    references public.tasks (user_id, group_id, task_id) on delete cascade
);

alter table public.artifacts enable row level security;
revoke all on public.artifacts from anon;
grant select, insert, update, delete on public.artifacts to authenticated;

drop policy if exists artifacts_select_own on public.artifacts;
create policy artifacts_select_own on public.artifacts
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists artifacts_insert_own on public.artifacts;
create policy artifacts_insert_own on public.artifacts
  for insert to authenticated with check (
    auth.uid() = user_id
    and (task_id is null or exists (
      select 1 from public.tasks t where t.user_id = auth.uid() and t.group_id = artifacts.group_id and t.task_id = artifacts.task_id
    ))
  );
drop policy if exists artifacts_update_own on public.artifacts;
create policy artifacts_update_own on public.artifacts
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists artifacts_delete_own on public.artifacts;
create policy artifacts_delete_own on public.artifacts
  for delete to authenticated using (auth.uid() = user_id);
