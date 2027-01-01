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
    and providers <@ '["github","email","apple"]'::jsonb
    and (
      ((providers ? 'github' or providers ? 'apple') and j->'amr' @> '[{"method":"oauth"}]'::jsonb)
      or (providers ? 'email' and j->'amr' @> '[{"method":"password"}]'::jsonb
          and public.onagents_email_confirmed())
    ), false
  ) from identity;
$$;
