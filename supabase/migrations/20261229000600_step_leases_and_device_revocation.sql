-- Step-level lease sweep (independent of task lease) and device un-revoke prevention.
-- Idempotent. Apply after 20261229000500_relay_and_session_sync.sql.

drop policy if exists devices_update_own on public.devices;
create policy devices_update_own on public.devices
  for update to authenticated
  using (auth.uid() = user_id and revoked_at is null)
  with check (auth.uid() = user_id and revoked_at is null);

create or replace function public.coordinator_sweep_expired(p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now bigint := extract(epoch from now())::bigint;
  v_limit integer := greatest(1, least(coalesce(p_limit, 100), 500));
  v_cand record;
  v_g public.groups%rowtype;
  v_t public.tasks%rowtype;
  v_s public.task_steps%rowtype;
  v_ev public.group_events%rowtype;
  v_old_epoch bigint;
  v_old_attempt integer;
  v_seq bigint;
  v_out jsonb := '[]'::jsonb;
  v_steps_out jsonb := '[]'::jsonb;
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
    limit v_limit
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

  for v_cand in
    select s.id as step_pk, s.user_id, s.group_id, s.task_id
    from public.task_steps s
    join public.tasks t
      on t.user_id = s.user_id and t.group_id = s.group_id and t.task_id = s.task_id
    where t.status = 'running'
      and t.lease_expires_at is not null and t.lease_expires_at >= v_now
      and s.status in ('assigned', 'running')
      and s.epoch = t.epoch
      and s.lease_expires_at is not null and s.lease_expires_at < v_now
    order by s.lease_expires_at
    limit v_limit
  loop
    select * into v_g from public.groups
    where user_id = v_cand.user_id and group_id = v_cand.group_id
    for update;
    if not found then continue; end if;

    select * into v_t from public.tasks
    where user_id = v_cand.user_id and group_id = v_cand.group_id and task_id = v_cand.task_id
    for update;
    if not found or v_t.status <> 'running' or v_t.lease_expires_at is null or v_t.lease_expires_at < v_now then
      continue;
    end if;

    select * into v_s from public.task_steps
    where id = v_cand.step_pk
    for update;
    if not found or v_s.epoch <> v_t.epoch or v_s.status not in ('assigned', 'running')
      or v_s.lease_expires_at is null or v_s.lease_expires_at >= v_now then
      continue;
    end if;

    v_old_attempt := v_s.attempt;
    update public.task_steps
    set status = 'pending', claimed_by_device_id = null, lease_expires_at = null,
        attempt = attempt + 1, updated_at = v_now
    where id = v_s.id returning * into v_s;

    v_seq := v_g.last_seq + 1;
    insert into public.group_events (
      user_id, group_id, seq, event_id, task_id, sender_kind, sender_id, kind, body, membership_version
    ) values (
      v_s.user_id, v_s.group_id, v_seq, 'ev-' || replace(gen_random_uuid()::text, '-', ''),
      v_s.task_id, 'system', 'coordinator', 'task.step_lease_expired',
      jsonb_build_object('task_id', v_s.task_id, 'step_id', v_s.step_id, 'epoch', v_s.epoch,
        'from_attempt', v_old_attempt, 'to_attempt', v_s.attempt, 'reason', 'step_lease_expired'),
      v_g.membership_version
    ) returning * into v_ev;

    update public.groups set last_seq = v_seq, revision = revision + 1, updated_at = v_now where id = v_g.id;

    v_steps_out := v_steps_out || jsonb_build_array(jsonb_build_object('step', to_jsonb(v_s), 'event', to_jsonb(v_ev)));
  end loop;

  return jsonb_build_object('ok', true, 'requeued', v_out, 'step_leases_reset', v_steps_out);
end;
$$;

revoke all on function public.coordinator_sweep_expired(integer) from public, anon, authenticated;
grant execute on function public.coordinator_sweep_expired(integer) to service_role;

revoke all on function public.coordinator_commit(jsonb) from public, anon, authenticated;
grant execute on function public.coordinator_commit(jsonb) to service_role;

notify pgrst, 'reload schema';
