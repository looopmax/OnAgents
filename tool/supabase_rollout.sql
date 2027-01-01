-- Only system catalog metadata. No tenant rows, user identifiers or secrets.
with wanted(name) as (
  select unnest(array[
    'profiles','devices','pairing_invites','punch_signals','agents',
    'groups','group_members','group_events','tasks','task_steps','artifacts',
    'relay_envelopes','agent_sessions','agent_session_events'
  ])
), tables as (
  select c.oid, c.relname, c.relrowsecurity
  from wanted join pg_catalog.pg_class c on c.relname = wanted.name
    and c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
), policies as (
  select p.tablename, p.policyname, p.permissive, p.roles, p.cmd,
    replace(p.qual, 'public.', '') as q, replace(p.with_check, 'public.', '') as wc
  from pg_catalog.pg_policies p join tables t on t.relname = p.tablename
  where p.schemaname = 'public'
), funcs as (
  select p.proname, p.prosecdef, p.provolatile, p.proconfig,
    encode(sha256(convert_to(replace(p.prosrc, chr(13), ''), 'UTF8')), 'hex') as body_hash,
    has_function_privilege('anon', p.oid, 'execute') as anon,
    has_function_privilege('authenticated', p.oid, 'execute') as client,
    has_function_privilege('service_role', p.oid, 'execute') as service
  from pg_catalog.pg_proc p where p.oid in (
    to_regprocedure('public.coordinator_commit(jsonb)'),
    to_regprocedure('public.coordinator_sweep_expired(integer)'),
    to_regprocedure('public.onagents_github_session()'),
    to_regprocedure('public.onagents_backup_session_active()'),
    to_regprocedure('public.remove_account_device(uuid,text,uuid)'),
    to_regprocedure('public.onagents_email_confirmed()'),
    to_regprocedure('public.onagents_task_copies(uuid,jsonb)'),
    to_regprocedure('onagents_task_private.guard_copy()')
  )
), devices as (
  select column_name, data_type, column_default, is_nullable
  from information_schema.columns where table_schema = 'public' and table_name = 'devices'
), checks as (
  select pg_get_expr(conbin, conrelid) as expr from pg_catalog.pg_constraint
  where conrelid = to_regclass('public.devices') and contype = 'c' and convalidated
)
select
  (select count(*) = 14 and bool_and(
      relrowsecurity
      and not has_table_privilege('anon', oid, 'select,insert,update,delete,truncate')
      and has_table_privilege('authenticated', oid, 'select')
      and not has_table_privilege('authenticated', oid, 'truncate')
      and (relname in ('profiles','devices','agents','pairing_invites','punch_signals')
        or not has_table_privilege('authenticated', oid, 'insert,update,delete'))
    ) from tables) as base_rls,
  (select count(*) = 2 from funcs where proname in ('coordinator_commit','coordinator_sweep_expired')
    and prosecdef and service and not anon and not client) as rpc_grants,
  exists (select from devices where column_name = 'relay_pubkey' and data_type = 'text') as relay,
  (select body_hash from funcs where proname = 'coordinator_sweep_expired') as sweep_hash,
  (select q from policies where tablename = 'devices' and policyname = 'devices_update_own'
    and cmd = 'UPDATE' and roles = '{authenticated}' and permissive = 'PERMISSIVE' and q = wc) as device_policy,
  (select count(*) from policies where policyname = 'onagents_require_github') as github_count,
  (select count(*) = 14 from policies where policyname = 'onagents_require_github'
    and cmd = 'ALL' and roles = '{authenticated}' and q = wc and permissive = 'RESTRICTIVE'
    and q = '( SELECT onagents_github_session() AS onagents_github_session)') as github_policies,
  (select body_hash from funcs where proname = 'onagents_github_session') as github_hash,
  exists (select from funcs where proname = 'onagents_github_session'
    and client and not anon and not prosecdef and provolatile = 's' and 'search_path=""' = any(proconfig)) as github_grants,
  (select body_hash from funcs where proname = 'onagents_backup_session_active'
    and client and not anon and not service and prosecdef and 'search_path=""' = any(proconfig)) as backup_hash,
  (to_regnamespace('onagents_backup_private') is null
    and not exists (select from funcs where proname = 'onagents_backup_session_active')) as backup_absent,
  (select body_hash from funcs where proname = 'remove_account_device'
    and client and not anon and not service and prosecdef and 'search_path=""' = any(proconfig)
    and exists (select from devices where column_name = 'client_info' and data_type = 'jsonb')) as remove_hash,
  (not exists (select from funcs where proname = 'remove_account_device')
    and not exists (select from devices where column_name = 'client_info')) as remove_absent,
  (select body_hash from funcs where proname = 'onagents_email_confirmed'
    and client and not anon and not service and prosecdef and provolatile = 's'
    and 'search_path=""' = any(proconfig)) as email_hash,
  (not exists (select from funcs where proname = 'onagents_email_confirmed')) as email_absent,
  (select count(*) from devices where column_name in ('activity','activity_at')) as activity_count,
  (select count(*) = 2 from devices where is_nullable = 'NO' and (
    (column_name = 'activity' and data_type = 'text' and column_default = '''unknown''::text')
    or (column_name = 'activity_at' and data_type = 'bigint' and column_default = '0')
  )) and exists (select from checks where expr = '(activity_at >= 0)')
    and exists (select from checks where expr = $c$(activity = ANY (ARRAY['unknown'::text, 'idle'::text, 'busy'::text, 'suspending'::text]))$c$)
  as activity_ready,
  (to_regnamespace('onagents_task_private') is null
    and not exists (select from pg_catalog.pg_proc where proname = 'onagents_task_copies'
        and pronamespace = 'public'::regnamespace)
    and not exists (select from pg_catalog.pg_trigger where tgname='onagents_guard_task_copy'
        and tgrelid in ('public.agent_sessions'::regclass,'public.agent_session_events'::regclass))
  ) as copy_absent,
  (select body_hash from funcs where proname = 'onagents_task_copies') as copy_hash,
  (select body_hash from funcs where proname = 'guard_copy') as guard_hash,
  (exists (select from funcs where proname = 'onagents_task_copies'
      and client and not anon and not service and prosecdef and 'search_path=""' = any(proconfig))
   and (select count(*) = 1 from pg_catalog.pg_proc where proname = 'onagents_task_copies'
      and pronamespace = 'public'::regnamespace)
   and exists (select from funcs where proname = 'guard_copy'
      and not client and not anon and not service and prosecdef and 'search_path=""' = any(proconfig))
   and exists (select from pg_catalog.pg_class c
      where c.oid = to_regclass('onagents_task_private.generations') and c.relrowsecurity
      and not exists (select from unnest(array['anon','authenticated','service_role']) as x(role_name)
        where has_schema_privilege(x.role_name, c.relnamespace, 'usage,create') or
              has_table_privilege(x.role_name, c.oid, 'select,insert,update,delete,truncate')))
   and (select count(*)=2 from pg_catalog.pg_trigger
       where tgname='onagents_guard_task_copy' and tgenabled='O' and tgtype=23 and tgqual is null
       and tgfoid = to_regprocedure('onagents_task_private.guard_copy()')
       and tgrelid in ('public.agent_sessions'::regclass,'public.agent_session_events'::regclass))
  ) as copy_ready;
