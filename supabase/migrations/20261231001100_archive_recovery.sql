-- Account-scoped wrapped keys. This migration neither uploads history nor
-- modifies existing device registrations until recovery is explicitly confirmed.
create schema if not exists onagents_backup_private;
revoke all on schema onagents_backup_private from public, anon, authenticated, service_role;
create table if not exists onagents_backup_private.grants (
 owner uuid not null references auth.users(id) on delete cascade, archive text not null,
 checksum text not null, proof_hash bytea not null, wrapped text not null,
 device uuid not null, session_id uuid not null, primary key(owner,archive)
);
create table if not exists onagents_backup_private.retired (
 owner uuid not null references auth.users(id) on delete cascade,
 session_id uuid not null, cert text not null, primary key(owner,session_id)
);
-- Capture the authenticated login that first enrolled each certificate.
-- An UPDATE or an upsert of an existing row cannot claim that identity.
create table if not exists onagents_backup_private.enrollments (
 owner uuid not null references auth.users(id) on delete cascade, cert text not null,
 device uuid not null, session_id uuid not null, primary key(owner,cert)
);
alter table onagents_backup_private.enrollments enable row level security;
create or replace function onagents_backup_private.record_enrollment()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.user_id=auth.uid() and public.onagents_github_session() and auth.jwt()->>'session_id' is not null then
   insert into onagents_backup_private.enrollments values(new.user_id,new.cert_sha256,new.id,(auth.jwt()->>'session_id')::uuid)
   on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function onagents_backup_private.record_enrollment() from public, anon, authenticated, service_role;
drop trigger if exists onagents_backup_enroll on public.devices;
create trigger onagents_backup_enroll after insert on public.devices
for each row execute function onagents_backup_private.record_enrollment();
revoke all on all tables in schema onagents_backup_private from public, anon, authenticated, service_role;
alter table onagents_backup_private.grants enable row level security;
alter table onagents_backup_private.retired enable row level security;

create or replace function public.onagents_backup_session_active()
returns boolean language sql stable security definer set search_path='' as $$
  select not exists(select 1 from onagents_backup_private.retired r
   where r.owner=auth.uid() and r.session_id::text=auth.jwt()->>'session_id')
$$;
revoke all on function public.onagents_backup_session_active() from public, anon, service_role;
grant execute on function public.onagents_backup_session_active() to authenticated;

-- Existing account RLS and security-definer copy RPCs use this same GitHub predicate.
create or replace function public.onagents_github_session()
returns boolean
language sql stable security invoker
set search_path = ''
as $$
  with claims as (select auth.jwt() as j)
  select coalesce(
    public.onagents_backup_session_active()
    and auth.uid() is not null
    and j->>'sub' = auth.uid()::text
    and j->>'role' = 'authenticated'
    and j->>'client_id' is null
    and coalesce(j->>'is_anonymous', 'false') = 'false'
    and j->'amr' @> '[{"method":"oauth"}]'::jsonb
    and case
      when j->'app_metadata'->'providers' is null then
        j->'app_metadata'->>'provider' = 'github'
      else
        j->'app_metadata'->'providers' @> '["github"]'::jsonb
        and j->'app_metadata'->'providers' <@ '["github","email"]'::jsonb
    end,
    false
  ) from claims;
$$;

create or replace function onagents_backup_private.guard_device()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.revoked_at is null and exists(select 1 from onagents_backup_private.retired
    where owner=new.user_id and cert=new.cert_sha256) then
    raise exception 'retired device' using errcode='42501';
 end if;
 return new;
end $$;
revoke all on function onagents_backup_private.guard_device() from public, anon, authenticated, service_role;
drop trigger if exists onagents_retired_backup_device on public.devices;
create trigger onagents_retired_backup_device before insert or update on public.devices
for each row execute function onagents_backup_private.guard_device();

create or replace function public.onagents_backup_access(
 p_device uuid, p_archive text, p_action text, p_checksum text,
 p_proof text, p_wrapped text, p_new_proof text, p_retire boolean
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid := auth.uid(); sid uuid := (auth.jwt()->>'session_id')::uuid;
 g onagents_backup_private.grants%rowtype; origin_cert text;
begin
 if not public.onagents_github_session() or sid is null or u is null or
    p_archive is null or p_archive !~ '^[0-9a-f]{32}$' or
    p_checksum is null or p_checksum !~ '^[0-9a-f]{64}$' or
    p_proof is null or p_proof !~ '^[0-9a-f]{64}$' or p_action is null or
    p_retire is null or p_wrapped is null or p_new_proof is null then
    raise exception 'archive unavailable' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 if not public.onagents_backup_session_active() or not exists(
     select 1 from public.devices d where d.id=p_device and d.user_id=u and d.revoked_at is null
     and not exists(select 1 from onagents_backup_private.retired r where r.owner=u and r.cert=d.cert_sha256))
 then raise exception 'archive unavailable' using errcode='42501'; end if;
 if p_action='create' and p_wrapped ~ '^[0-9a-f]{120}$' and p_new_proof='' and not p_retire then
   insert into onagents_backup_private.grants values(u,p_archive,p_checksum,sha256(decode(p_proof,'hex')),p_wrapped,p_device,sid);
   return jsonb_build_object('ok',true);
 end if;
 select * into g from onagents_backup_private.grants where owner=u and archive=p_archive for update;
 if not found or g.checksum<>p_checksum or g.proof_hash<>sha256(decode(p_proof,'hex')) then
    raise exception 'archive unavailable' using errcode='42501';
 end if;
 if p_action='read' and p_wrapped='' and p_new_proof='' and not p_retire then
   return jsonb_build_object('wrapped',g.wrapped,'origin',g.device,'can_retire',g.device<>p_device and g.session_id<>sid and exists(
     select 1 from onagents_backup_private.enrollments e join public.devices d on d.id=e.device and d.cert_sha256=e.cert and d.user_id=e.owner
     where e.owner=u and e.device=g.device and e.session_id=g.session_id));
 end if;
 if p_action='rotate' and p_wrapped ~ '^[0-9a-f]{120}$' and
    p_new_proof ~ '^[0-9a-f]{64}$' and p_proof<>p_new_proof then
   if p_retire then
     if g.session_id=sid or g.device=p_device then raise exception 'cannot retire current device' using errcode='42501'; end if;
     select cert_sha256 into origin_cert from public.devices where id=g.device and user_id=u for update;
     if not found or not exists(select 1 from onagents_backup_private.enrollments
         where owner=u and cert=origin_cert and device=g.device and session_id=g.session_id) then raise exception 'unknown original device' using errcode='42501'; end if;
     insert into onagents_backup_private.retired values(u,g.session_id,origin_cert) on conflict do nothing;
     update public.devices set revoked_at=coalesce(revoked_at,extract(epoch from now())::bigint) where id=g.device and user_id=u;
   end if;
   update onagents_backup_private.grants set wrapped=p_wrapped,proof_hash=sha256(decode(p_new_proof,'hex')),
     device=p_device,session_id=sid where owner=u and archive=p_archive;
   return jsonb_build_object('ok',true);
 end if;
 raise exception 'archive unavailable' using errcode='42501';
end $$;
revoke all on function public.onagents_backup_access(uuid,text,text,text,text,text,text,boolean) from public, anon, service_role;
grant execute on function public.onagents_backup_access(uuid,text,text,text,text,text,text,boolean) to authenticated;
