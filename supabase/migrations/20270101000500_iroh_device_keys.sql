-- Public endpoint binding only. Existing devices RLS applies, and legacy
-- heartbeat upserts omit all three fields. Certificate signatures are verified
-- by the connecting peer against its authorized Host pin, never trusted by shape.
alter table public.devices
  add column if not exists iroh_endpoint_id text,
  add column if not exists iroh_binding_sig text,
  add column if not exists iroh_key_version bigint;

alter table public.devices drop constraint if exists onagents_iroh_binding;
alter table public.devices add constraint onagents_iroh_binding check (
  (iroh_endpoint_id is null and iroh_binding_sig is null and iroh_key_version is null)
  or (iroh_endpoint_id is not null and iroh_binding_sig is not null and iroh_key_version is not null
    and iroh_endpoint_id ~ '^[0-9a-f]{64}$'
    and length(iroh_binding_sig) between 4 and 8192
    and length(iroh_binding_sig) % 4 = 0
    and iroh_binding_sig ~ '^[A-Za-z0-9+/]+={0,2}$'
    and iroh_key_version > 0)
);

create unique index if not exists onagents_iroh_active_key
  on public.devices (user_id, iroh_endpoint_id)
  where revoked_at is null and iroh_endpoint_id is not null;

create or replace function public.onagents_iroh_guard()
returns trigger language plpgsql security invoker set search_path = ''
as $$
begin
  if old.iroh_key_version is not null and (
    new.iroh_key_version is null or new.iroh_key_version < old.iroh_key_version
    or (new.iroh_endpoint_id is distinct from old.iroh_endpoint_id
      and new.iroh_key_version = old.iroh_key_version)
  ) then
    raise exception 'iroh key version conflict' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke all on function public.onagents_iroh_guard() from public, anon, authenticated, service_role;
drop trigger if exists onagents_iroh_guard on public.devices;
create trigger onagents_iroh_guard before update of iroh_endpoint_id, iroh_key_version
  on public.devices for each row execute function public.onagents_iroh_guard();
