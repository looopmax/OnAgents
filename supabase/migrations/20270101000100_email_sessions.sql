-- Consult the current Auth row, never editable user metadata.
create or replace function public.onagents_email_confirmed()
returns boolean language sql stable security definer set search_path='' as $$
  select exists (
    select 1 from auth.users u
    where u.id = auth.uid() and u.email_confirmed_at is not null
      and u.email <> '' and u.email = auth.jwt()->>'email'
  );
$$;
revoke all on function public.onagents_email_confirmed() from public, anon, service_role;
grant execute on function public.onagents_email_confirmed() to authenticated;

-- Retain the RPC name shared by existing restrictive policies and clients.
create or replace function public.onagents_github_session()
returns boolean
language sql stable security invoker
set search_path = ''
as $$
  with claims as (select auth.jwt() as j),
  identity as (
    select j, coalesce(j->'app_metadata'->'providers',
      jsonb_build_array(j->'app_metadata'->>'provider')) as providers from claims
  )
  select coalesce(
    public.onagents_backup_session_active()
    and auth.uid() is not null
    and j->>'sub' = auth.uid()::text
    and j->>'role' = 'authenticated'
    and j->>'client_id' is null
    and coalesce(j->>'is_anonymous', 'false') = 'false'
    and jsonb_typeof(providers) = 'array'
    and providers <@ '["github","email"]'::jsonb
    and (
      (providers ? 'github' and j->'amr' @> '[{"method":"oauth"}]'::jsonb)
      or (providers ? 'email' and j->'amr' @> '[{"method":"password"}]'::jsonb
          and public.onagents_email_confirmed())
    ), false
  ) from identity;
$$;
