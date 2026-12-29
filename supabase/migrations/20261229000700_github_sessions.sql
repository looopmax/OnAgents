-- An authenticated Supabase user can also have a password or a linked
-- identity. Require OAuth on this session, not just an account link. The
-- project must enable GitHub as its only external OAuth provider.
create or replace function public.onagents_github_session()
returns boolean
language sql stable security invoker
set search_path = ''
as $$
  with claims as (select auth.jwt() as j)
  select coalesce(
    auth.uid() is not null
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

revoke all on function public.onagents_github_session() from public, anon;
grant execute on function public.onagents_github_session() to authenticated;

-- Restrictive policies are ANDed with each table's existing ownership,
-- revocation and operation-specific policies. Never replace those policies.
do $$
declare
  rel text;
begin
  foreach rel in array array[
    'profiles', 'devices', 'pairing_invites', 'punch_signals', 'agents',
    'groups', 'group_members', 'group_events', 'tasks', 'task_steps',
    'artifacts', 'relay_envelopes', 'agent_sessions', 'agent_session_events'
  ] loop
    execute format('drop policy if exists onagents_require_github on public.%I', rel);
    execute format(
      'create policy onagents_require_github on public.%I as restrictive for all to authenticated
       using ((select public.onagents_github_session()))
       with check ((select public.onagents_github_session()))', rel
    );
  end loop;
end $$;
