-- Global centralized coordinator support: nullable coordinator_device_id,
-- task/step execution leases, atomic coordinator commit + lease sweep RPCs,
-- and single-writer table grants (clients read + Realtime; coordinator writes).
-- Idempotent. Apply after 20261229000300_harden_table_grants.sql.

alter table public.groups alter column coordinator_device_id drop not null;

alter table public.groups add column if not exists last_seq bigint not null default 0;
update public.groups g
set last_seq = sub.max_seq
from (
  select user_id, group_id, coalesce(max(seq), 0) as max_seq
  from public.group_events group by user_id, group_id
) sub
where g.user_id = sub.user_id and g.group_id = sub.group_id and g.last_seq < sub.max_seq;

alter table public.tasks add column if not exists claimed_by_device_id uuid references public.devices(id) on delete set null;
alter table public.tasks add column if not exists lease_expires_at bigint;
create index if not exists tasks_active_lease_idx on public.tasks (lease_expires_at)
  where status = 'running' and lease_expires_at is not null;

alter table public.task_steps add column if not exists claimed_by_device_id uuid references public.devices(id) on delete set null;
alter table public.task_steps add column if not exists lease_expires_at bigint;
alter table public.task_steps add column if not exists result jsonb not null default '{}'::jsonb;

revoke insert, update, delete on public.groups, public.group_members, public.tasks,
  public.task_steps, public.artifacts from anon, authenticated;
revoke insert on public.group_events from anon, authenticated;
grant select on public.groups, public.group_members, public.group_events, public.tasks,
  public.task_steps, public.artifacts to authenticated;

create or replace function public.coordinator_commit(req jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := (req->>'user_id')::uuid;
  v_gid text := req->>'group_id';
  v_now bigint := extract(epoch from now())::bigint;
  v_g public.groups%rowtype;
  v_ev public.group_events%rowtype;
  v_existing public.group_events%rowtype;
  v_event jsonb := case when jsonb_typeof(req->'event') = 'object' then req->'event' else null end;
  v_cmd text := nullif(v_event->>'command_id', '');
  v_evid text := v_event->>'event_id';
  v_new_mv bigint;
  v_seq bigint;
  v_item jsonb;
  v_op text;
  v_row public.tasks%rowtype;
  v_srow public.task_steps%rowtype;
  v_task_out jsonb := null;
  v_tasks jsonb := '[]'::jsonb;
  v_steps jsonb := '[]'::jsonb;
  v_art jsonb := null;
  v_arow public.artifacts%rowtype;
  v_art_id text;
  v_art_ver int;
  v_max_ver int;
  v_patch jsonb;
  v_sender_dev uuid := nullif(v_event->>'sender_device_id', '')::uuid;
begin
  select * into v_g from public.groups
  where user_id = v_uid and group_id = v_gid
  for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'GROUP_NOT_FOUND', 'message', 'group not found');
  end if;

  if v_cmd is not null then
    select * into v_existing from public.group_events
    where user_id = v_uid and group_id = v_gid and command_id = v_cmd;
    if found then
      if v_existing.kind <> (v_event->>'kind')
        or v_existing.sender_kind <> (v_event->>'sender_kind')
        or v_existing.sender_id <> (v_event->>'sender_id')
        or (v_existing.body - 'lease_expires_at') <> (coalesce(v_event->'body', '{}'::jsonb) - 'lease_expires_at')
        or coalesce(v_existing.task_id, '') <> coalesce(v_event->>'task_id', '') then
        return jsonb_build_object('ok', false, 'code', 'COMMAND_CONFLICT', 'message', 'command_id already used with different content', 'event', to_jsonb(v_existing));
      end if;
      return jsonb_build_object('ok', true, 'deduplicated', true, 'seq', v_existing.seq,
        'membership_version', v_g.membership_version, 'group_revision', v_g.revision, 'event', to_jsonb(v_existing));
    end if;
  end if;

  if v_evid is not null then
    select * into v_existing from public.group_events
    where user_id = v_uid and group_id = v_gid and event_id = v_evid;
    if found then
      if coalesce(v_existing.command_id, '') = coalesce(v_cmd, '') and v_existing.body = coalesce(v_event->'body', '{}'::jsonb) then
        return jsonb_build_object('ok', true, 'deduplicated', true, 'seq', v_existing.seq,
          'membership_version', v_g.membership_version, 'group_revision', v_g.revision, 'event', to_jsonb(v_existing));
      end if;
      return jsonb_build_object('ok', false, 'code', 'EVENT_CONFLICT', 'message', 'event_id already used');
    end if;
  end if;

  if req->>'expected_group_revision' is not null
    and v_g.revision <> (req->>'expected_group_revision')::bigint then
    return jsonb_build_object('ok', false, 'code', 'REVISION_CONFLICT', 'current_revision', v_g.revision);
  end if;

  if req->>'expected_membership_version' is not null
    and v_g.membership_version <> (req->>'expected_membership_version')::bigint then
    return jsonb_build_object('ok', false, 'code', 'MEMBERSHIP_CONFLICT',
      'membership_version', v_g.membership_version);
  end if;

  if v_sender_dev is not null and not exists (
    select 1 from public.devices d where d.id = v_sender_dev and d.user_id = v_uid and d.revoked_at is null
  ) then
    return jsonb_build_object('ok', false, 'code', 'INVALID_SENDER_DEVICE');
  end if;
  if v_event is not null and v_event->>'sender_kind' = 'user' and (v_event->>'sender_id') <> v_uid::text then
    return jsonb_build_object('ok', false, 'code', 'SENDER_MISMATCH');
  end if;

  for v_item in select value from jsonb_array_elements(coalesce(req->'member_ops', '[]'::jsonb)) loop
    if (v_item->>'op') = 'upsert' then
      if not exists (
        select 1 from public.devices d
        where d.id = (v_item->>'host_device_id')::uuid and d.user_id = v_uid and d.revoked_at is null
      ) then
        return jsonb_build_object('ok', false, 'code', 'INVALID_HOST_DEVICE', 'agent_id', v_item->>'agent_id');
      end if;
    end if;
  end loop;

  for v_item in select value from jsonb_array_elements(coalesce(req->'task_ops', '[]'::jsonb)) loop
    v_op := v_item->>'op';
    if v_op = 'insert' then
      if exists (select 1 from public.tasks t where t.user_id = v_uid and t.group_id = v_gid and t.task_id = v_item->>'task_id') then
        return jsonb_build_object('ok', false, 'code', 'TASK_EXISTS', 'task_id', v_item->>'task_id');
      end if;
    elsif v_op in ('update', 'lease') then
      select * into v_row from public.tasks
      where user_id = v_uid and group_id = v_gid and task_id = v_item->>'task_id'
      for update;
      if not found then
        return jsonb_build_object('ok', false, 'code', 'TASK_NOT_FOUND', 'task_id', v_item->>'task_id');
      end if;
      if v_item->>'expected_revision' is not null and v_row.revision <> (v_item->>'expected_revision')::bigint then
        return jsonb_build_object('ok', false, 'code', 'TASK_REVISION_CONFLICT', 'task_id', v_row.task_id, 'task', to_jsonb(v_row));
      end if;
      if v_item->>'expected_epoch' is not null and v_row.epoch <> (v_item->>'expected_epoch')::bigint then
        return jsonb_build_object('ok', false, 'code', 'STALE_EPOCH', 'task_id', v_row.task_id, 'epoch', v_row.epoch, 'task', to_jsonb(v_row));
      end if;
      if v_op = 'lease' then
        if v_row.status <> 'running' or coalesce(v_row.claimed_by_device_id::text, '') <> (v_item->>'expected_device_id') then
          return jsonb_build_object('ok', false, 'code', 'LEASE_LOST', 'task', to_jsonb(v_row));
        end if;
      end if;
    end if;
  end loop;

  for v_item in select value from jsonb_array_elements(coalesce(req->'step_ops', '[]'::jsonb)) loop
    v_op := v_item->>'op';
    if v_op = 'insert' then
      if exists (
        select 1 from public.task_steps s
        where s.user_id = v_uid and s.group_id = v_gid and s.task_id = v_item->>'task_id'
          and s.epoch = (v_item->>'epoch')::bigint and s.step_id = v_item->>'step_id'
          and s.attempt = coalesce((v_item->>'attempt')::int, 1)
      ) then
        return jsonb_build_object('ok', false, 'code', 'STEP_EXISTS', 'step_id', v_item->>'step_id');
      end if;
    else
      select * into v_srow from public.task_steps
      where user_id = v_uid and group_id = v_gid and task_id = v_item->>'task_id'
        and epoch = (v_item->>'epoch')::bigint and step_id = v_item->>'step_id'
        and attempt = coalesce((v_item->>'attempt')::int, 1)
      for update;
      if not found then
        return jsonb_build_object('ok', false, 'code', 'STEP_NOT_FOUND', 'step_id', v_item->>'step_id');
      end if;
      if v_item->>'expected_status' is not null and v_srow.status <> (v_item->>'expected_status') then
        return jsonb_build_object('ok', false, 'code', 'STEP_CONFLICT', 'step', to_jsonb(v_srow));
      end if;
    end if;
  end loop;

  v_new_mv := v_g.membership_version + case when coalesce((req->>'bump_membership')::boolean, false) then 1 else 0 end;

  for v_item in select value from jsonb_array_elements(coalesce(req->'member_ops', '[]'::jsonb)) loop
    if (v_item->>'op') = 'upsert' then
      insert into public.group_members (user_id, group_id, agent_id, host_device_id, duty, membership_version, left_at)
      values (v_uid, v_gid, v_item->>'agent_id', (v_item->>'host_device_id')::uuid,
              coalesce(nullif(v_item->>'duty', ''), 'member'), v_new_mv, null)
      on conflict (user_id, group_id, agent_id) do update
        set host_device_id = excluded.host_device_id,
            duty = excluded.duty,
            membership_version = v_new_mv,
            left_at = null;
    elsif (v_item->>'op') = 'remove' then
      update public.group_members
      set left_at = v_now, membership_version = v_new_mv
      where user_id = v_uid and group_id = v_gid and agent_id = v_item->>'agent_id';
    end if;
  end loop;

  for v_item in select value from jsonb_array_elements(coalesce(req->'task_ops', '[]'::jsonb)) loop
    v_op := v_item->>'op';
    v_patch := coalesce(v_item->'patch', '{}'::jsonb);
    if v_op = 'insert' then
      insert into public.tasks (
        user_id, group_id, task_id, goal, acceptance, status, assignee_agent_id,
        membership_version, epoch, claimed_by_device_id, lease_expires_at
      ) values (
        v_uid, v_gid, v_item->>'task_id', v_item->>'goal', coalesce(v_item->>'acceptance', ''),
        coalesce(v_item->>'status', 'queued'), nullif(v_item->>'assignee_agent_id', ''),
        v_new_mv, coalesce((v_item->>'epoch')::bigint, 1),
        nullif(v_item->>'claimed_by_device_id', '')::uuid, nullif(v_item->>'lease_expires_at', '')::bigint
      ) returning * into v_row;
      v_tasks := v_tasks || jsonb_build_array(to_jsonb(v_row));
      v_task_out := to_jsonb(v_row);
    elsif v_op = 'update' then
      update public.tasks set
        status = case when v_patch ? 'status' then v_patch->>'status' else status end,
        assignee_agent_id = case when v_patch ? 'assignee_agent_id' then nullif(v_patch->>'assignee_agent_id', '') else assignee_agent_id end,
        epoch = case when v_patch ? 'epoch' then (v_patch->>'epoch')::bigint else epoch end,
        membership_version = case when v_patch ? 'membership_version' then (v_patch->>'membership_version')::bigint else v_new_mv end,
        claimed_by_device_id = case when v_patch ? 'claimed_by_device_id' then nullif(v_patch->>'claimed_by_device_id', '')::uuid else claimed_by_device_id end,
        lease_expires_at = case when v_patch ? 'lease_expires_at' then nullif(v_patch->>'lease_expires_at', '')::bigint else lease_expires_at end,
        revision = revision + 1,
        updated_at = v_now
      where user_id = v_uid and group_id = v_gid and task_id = v_item->>'task_id'
      returning * into v_row;
      v_tasks := v_tasks || jsonb_build_array(to_jsonb(v_row));
      v_task_out := to_jsonb(v_row);
    elsif v_op = 'lease' then
      update public.tasks set lease_expires_at = (v_item->>'lease_expires_at')::bigint, updated_at = v_now
      where user_id = v_uid and group_id = v_gid and task_id = v_item->>'task_id'
      returning * into v_row;
      v_task_out := to_jsonb(v_row);
    end if;
  end loop;

  for v_item in select value from jsonb_array_elements(coalesce(req->'step_ops', '[]'::jsonb)) loop
    v_op := v_item->>'op';
    v_patch := coalesce(v_item->'patch', '{}'::jsonb);
    if v_op = 'insert' then
      insert into public.task_steps (
        user_id, group_id, task_id, step_id, epoch, attempt, assignee_agent_id,
        depends_on, status, deadline_at, lease_expires_at, claimed_by_device_id, result
      ) values (
        v_uid, v_gid, v_item->>'task_id', v_item->>'step_id', (v_item->>'epoch')::bigint,
        coalesce((v_item->>'attempt')::int, 1), v_item->>'assignee_agent_id',
        coalesce(v_item->'depends_on', '[]'::jsonb), coalesce(v_item->>'status', 'pending'),
        nullif(v_item->>'deadline_at', '')::bigint, nullif(v_item->>'lease_expires_at', '')::bigint,
        nullif(v_item->>'claimed_by_device_id', '')::uuid, coalesce(v_item->'result', '{}'::jsonb)
      ) returning * into v_srow;
    else
      update public.task_steps set
        status = case when v_patch ? 'status' then v_patch->>'status' else status end,
        assignee_agent_id = case when v_patch ? 'assignee_agent_id' then v_patch->>'assignee_agent_id' else assignee_agent_id end,
        result = case when v_patch ? 'result' then v_patch->'result' else result end,
        deadline_at = case when v_patch ? 'deadline_at' then nullif(v_patch->>'deadline_at', '')::bigint else deadline_at end,
        lease_expires_at = case when v_patch ? 'lease_expires_at' then nullif(v_patch->>'lease_expires_at', '')::bigint else lease_expires_at end,
        claimed_by_device_id = case when v_patch ? 'claimed_by_device_id' then nullif(v_patch->>'claimed_by_device_id', '')::uuid else claimed_by_device_id end,
        updated_at = v_now
      where user_id = v_uid and group_id = v_gid and task_id = v_item->>'task_id'
        and epoch = (v_item->>'epoch')::bigint and step_id = v_item->>'step_id'
        and attempt = coalesce((v_item->>'attempt')::int, 1)
      returning * into v_srow;
    end if;
    v_steps := v_steps || jsonb_build_array(to_jsonb(v_srow));
  end loop;

  if req->'artifact_op' is not null and jsonb_typeof(req->'artifact_op') = 'object' then
    v_item := req->'artifact_op';
    if (v_item->>'op') = 'insert_version' then
      select coalesce(max(version), 0) into v_max_ver from public.artifacts
      where user_id = v_uid and group_id = v_gid and artifact_id = v_item->>'artifact_id';
      v_art_ver := v_max_ver + 1;
      insert into public.artifacts (
        user_id, group_id, task_id, artifact_id, version, parent_version, title,
        content_hash, uri, citations, open_issues, status
      ) values (
        v_uid, v_gid, nullif(v_item->>'task_id', ''), v_item->>'artifact_id', v_art_ver,
        case when v_max_ver = 0 then null else v_max_ver end,
        coalesce(v_item->>'title', ''), coalesce(v_item->>'content_hash', ''),
        coalesce(v_item->>'uri', ''), coalesce(v_item->'citations', '[]'::jsonb),
        coalesce(v_item->'open_issues', '[]'::jsonb), coalesce(v_item->>'status', 'submitted')
      ) returning * into v_arow;
      v_art := to_jsonb(v_arow);
    elsif (v_item->>'op') = 'set_status' then
      v_art_id := v_item->>'artifact_id';
      v_art_ver := (v_item->>'version')::int;
      update public.artifacts set status = v_item->>'status'
      where user_id = v_uid and group_id = v_gid and artifact_id = v_art_id and version = v_art_ver;
      select to_jsonb(a.*) into v_art from public.artifacts a
      where a.user_id = v_uid and a.group_id = v_gid and a.artifact_id = v_art_id and a.version = v_art_ver;
    end if;
  end if;

  if v_event is not null then
    v_seq := v_g.last_seq + 1;
    insert into public.group_events (
      user_id, group_id, seq, event_id, task_id, sender_kind, sender_id,
      sender_device_id, kind, reply_to, command_id, membership_version, body
    ) values (
      v_uid, v_gid, v_seq, v_evid, nullif(v_event->>'task_id', ''), v_event->>'sender_kind',
      v_event->>'sender_id', v_sender_dev, v_event->>'kind', nullif(v_event->>'reply_to', ''),
      v_cmd, v_new_mv, coalesce(v_event->'body', '{}'::jsonb)
    ) returning * into v_ev;

    update public.groups
    set last_seq = v_seq, membership_version = v_new_mv, revision = revision + 1, updated_at = v_now,
        lead_agent_id = case when req ? 'lead_agent_id' then nullif(req->>'lead_agent_id', '') else lead_agent_id end
    where id = v_g.id;
  else
    update public.groups set updated_at = v_now where id = v_g.id;
  end if;

  return jsonb_build_object(
    'ok', true, 'deduplicated', false, 'seq', v_g.last_seq + case when v_event is not null then 1 else 0 end,
    'membership_version', v_new_mv,
    'group_revision', v_g.revision + case when v_event is not null then 1 else 0 end,
    'event', case when v_ev.id is not null then to_jsonb(v_ev) else null end,
    'task', v_task_out, 'tasks', v_tasks, 'steps', v_steps, 'artifact', v_art
  );
end;
$$;

revoke all on function public.coordinator_commit(jsonb) from public, anon, authenticated;
grant execute on function public.coordinator_commit(jsonb) to service_role;

create or replace function public.coordinator_sweep_expired(p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now bigint := extract(epoch from now())::bigint;
  v_cand record;
  v_g public.groups%rowtype;
  v_t public.tasks%rowtype;
  v_ev public.group_events%rowtype;
  v_old_epoch bigint;
  v_seq bigint;
  v_out jsonb := '[]'::jsonb;
begin
  for v_cand in
    select t.user_id, t.group_id, t.task_id
    from public.tasks t
    where t.status = 'running' and t.lease_expires_at is not null and t.lease_expires_at < v_now
      and not exists (
        select 1 from public.task_steps s
        where s.user_id = t.user_id and s.group_id = t.group_id and s.task_id = t.task_id
          and s.epoch = t.epoch and s.status = 'running' and s.lease_expires_at is not null and s.lease_expires_at >= v_now
      )
    order by t.lease_expires_at
    limit greatest(1, least(coalesce(p_limit, 100), 500))
  loop
    select * into v_g from public.groups
    where user_id = v_cand.user_id and group_id = v_cand.group_id
    for update;
    if not found then continue; end if;
    select * into v_t from public.tasks
    where user_id = v_cand.user_id and group_id = v_cand.group_id and task_id = v_cand.task_id
    for update;
    if not found or v_t.status <> 'running' or v_t.lease_expires_at is null or v_t.lease_expires_at >= v_now then
      continue;
    end if;

    v_old_epoch := v_t.epoch;
    update public.tasks
    set status = 'queued', epoch = epoch + 1, claimed_by_device_id = null, lease_expires_at = null,
        revision = revision + 1, updated_at = v_now
    where id = v_t.id returning * into v_t;

    insert into public.task_steps (user_id, group_id, task_id, step_id, epoch, attempt, assignee_agent_id, depends_on, status)
    select s.user_id, s.group_id, s.task_id, s.step_id, v_t.epoch, 1, s.assignee_agent_id, s.depends_on, 'pending'
    from public.task_steps s
    where s.user_id = v_t.user_id and s.group_id = v_t.group_id and s.task_id = v_t.task_id and s.epoch = v_old_epoch
    on conflict do nothing;

    update public.task_steps
    set status = 'failed', updated_at = v_now
    where user_id = v_t.user_id and group_id = v_t.group_id and task_id = v_t.task_id
      and epoch = v_old_epoch and status in ('pending', 'assigned', 'running');

    v_seq := v_g.last_seq + 1;
    insert into public.group_events (
      user_id, group_id, seq, event_id, task_id, sender_kind, sender_id, kind, body, membership_version
    ) values (
      v_t.user_id, v_t.group_id, v_seq, 'ev-' || replace(gen_random_uuid()::text, '-', ''),
      v_t.task_id, 'system', 'coordinator', 'task.requeued',
      jsonb_build_object('task_id', v_t.task_id, 'from_epoch', v_old_epoch, 'to_epoch', v_t.epoch, 'reason', 'lease_expired'),
      v_t.membership_version
    ) returning * into v_ev;

    update public.groups set last_seq = v_seq, revision = revision + 1, updated_at = v_now where id = v_g.id;

    v_out := v_out || jsonb_build_array(jsonb_build_object('task', to_jsonb(v_t), 'event', to_jsonb(v_ev)));
  end loop;

  return jsonb_build_object('ok', true, 'requeued', v_out);
end;
$$;

revoke all on function public.coordinator_sweep_expired(integer) from public, anon, authenticated;
grant execute on function public.coordinator_sweep_expired(integer) to service_role;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'group_events') then
      execute 'alter publication supabase_realtime add table public.group_events';
    end if;
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'tasks') then
      execute 'alter publication supabase_realtime add table public.tasks';
    end if;
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'groups') then
      execute 'alter publication supabase_realtime add table public.groups';
    end if;
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'group_members') then
      execute 'alter publication supabase_realtime add table public.group_members';
    end if;
  end if;
end $$;

notify pgrst, 'reload schema';
