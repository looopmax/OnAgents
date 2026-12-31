alter table public.devices
  add column if not exists client_info jsonb
    check (jsonb_typeof(client_info) = 'object' and pg_column_size(client_info) <= 2048);

-- Keep the unique certificate row so a heartbeat upsert cannot re-enroll it.
drop policy if exists devices_delete_own on public.devices;
create policy devices_delete_own on public.devices
  for delete to authenticated using (auth.uid() = user_id and revoked_at is null);

create or replace function public.remove_account_device(
  p_device_id uuid, p_host_id text, p_current_device_id uuid
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  owner_id uuid := auth.uid();
begin
  if not public.onagents_github_session() or p_device_id = p_current_device_id then
    return false;
  end if;

  -- Serialize reciprocal removals in a consistent order.
  perform 1 from public.devices
    where user_id = owner_id and revoked_at is null
      and (id = p_current_device_id or (id = p_device_id and cert_sha256 = p_host_id))
    order by id for update;
  if not exists (select 1 from public.devices where id = p_current_device_id
                 and user_id = owner_id and revoked_at is null) then
    return false;
  end if;

  -- Older registrations have no enrollment session. Where known, also
  -- reject a caller passing another current ID to remove its own login.
  if exists (select 1 from onagents_backup_private.enrollments
             where owner = owner_id and device = p_device_id
               and session_id::text = auth.jwt()->>'session_id') then
    return false;
  end if;

  update public.devices set revoked_at = extract(epoch from now())::bigint
    where id = p_device_id and user_id = owner_id and cert_sha256 = p_host_id
      and revoked_at is null;
  return found;
end;
$$;

revoke all on function public.remove_account_device(uuid,text,uuid) from public, anon, service_role;
grant execute on function public.remove_account_device(uuid,text,uuid) to authenticated;
