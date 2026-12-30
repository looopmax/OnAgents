-- Account-scoped inspection and explicit erasure of desktop task copies.
-- Installing this migration does not modify existing task data.
create schema if not exists onagents_task_private;
revoke all on schema onagents_task_private from public, anon, authenticated, service_role;

create table if not exists onagents_task_private.generations (
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id uuid not null references public.devices(id) on delete cascade,
  generation text not null check (generation ~ '^[a-f0-9]{32}$'),
  primary key(user_id, device_id)
);
alter table onagents_task_private.generations enable row level security;
revoke all on onagents_task_private.generations from public, anon, authenticated, service_role;

-- The coordinator may still be delivering a chunk after a local opt-out.
-- Take the same device lock as the eraser. After a purge, require the new
-- generation in the stable session ID, including for a late first insert.
create or replace function onagents_task_private.guard_copy()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  active text;
begin
  if tg_op = 'UPDATE' and (old.user_id, old.origin_device_id, old.session_uid)
       is distinct from (new.user_id, new.origin_device_id, new.session_uid) then
    raise exception 'cannot move a task copy' using errcode = '23514';
  end if;
  perform 1 from public.devices
    where id = new.origin_device_id and user_id = new.user_id and revoked_at is null
    for share;
  if not found then
    raise exception 'inactive task origin' using errcode = '42501';
  end if;
  select generation into active from onagents_task_private.generations
    where user_id = new.user_id and device_id = new.origin_device_id;
  if active is not null and
     (length(new.session_uid) <> 67 or
      left(new.session_uid, 35) <> 's_' || active || '_' or
      right(new.session_uid, 32) !~ '^[a-f0-9]{32}$') then
    raise exception 'retired task copy generation' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke all on function onagents_task_private.guard_copy()
  from public, anon, authenticated, service_role;

drop trigger if exists onagents_guard_task_copy on public.agent_sessions;
create trigger onagents_guard_task_copy before insert or update on public.agent_sessions
  for each row execute function onagents_task_private.guard_copy();
drop trigger if exists onagents_guard_task_copy on public.agent_session_events;
create trigger onagents_guard_task_copy before insert or update on public.agent_session_events
  for each row execute function onagents_task_private.guard_copy();

-- No user ID or custom filter comes from the client. A first call returns
-- only counts and an opaque generation. Erasure needs that exact review,
-- and is confined to the selected active origin of this GitHub account.
create or replace function public.onagents_task_copies(
  p_device_id uuid, p_confirm jsonb default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  owner_id uuid := auth.uid();
  active text;
  session_count bigint;
  event_count bigint;
  review jsonb;
begin
  if not public.onagents_github_session() then
    raise exception 'GitHub login required' using errcode = '42501';
  end if;
  perform 1 from public.devices
    where id = p_device_id and user_id = owner_id and revoked_at is null
    for update;
  if not found then
    raise exception 'task origin unavailable' using errcode = '42501';
  end if;
  select generation into active from onagents_task_private.generations
    where user_id = owner_id and device_id = p_device_id;
  select count(*) into session_count from public.agent_sessions
    where user_id = owner_id and origin_device_id = p_device_id;
  select count(*) into event_count from public.agent_session_events
    where user_id = owner_id and origin_device_id = p_device_id;
  review := jsonb_build_object(
    'device_id', p_device_id, 'generation', coalesce(active, 'initial'),
    'sessions', session_count, 'events', event_count, 'deleted', false
  );
  if p_confirm is null then
    return review;
  end if;
  if p_confirm is distinct from review then
    raise exception 'refresh task copy review' using errcode = '40001';
  end if;
  active := replace(gen_random_uuid()::text, '-', '');
  insert into onagents_task_private.generations(user_id,device_id,generation)
    values(owner_id, p_device_id, active)
    on conflict (user_id,device_id) do update set generation = excluded.generation;
  delete from public.agent_session_events
    where user_id = owner_id and origin_device_id = p_device_id;
  delete from public.agent_sessions
    where user_id = owner_id and origin_device_id = p_device_id;
  return review || jsonb_build_object('generation', active, 'deleted', true);
end
$$;
revoke all on function public.onagents_task_copies(uuid, jsonb) from public, anon, service_role;
grant execute on function public.onagents_task_copies(uuid, jsonb) to authenticated;
