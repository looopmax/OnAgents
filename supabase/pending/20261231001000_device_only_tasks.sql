-- 0010, staged only. Keep outside supabase/migrations until separately approved.
-- Run after 0009 as a single transaction. No data changes, no expiry job.
-- Supabase's service role bypasses RLS. Block its table writes *and* the
-- pre-existing SECURITY DEFINER entry points. Preserve reads, foreign-key
-- cleanup, directory changes, and the 0009 owner-reviewed cleanup RPC.
do $migration$
declare
  resource regclass;
  principal text;
  rpc regprocedure;
begin
  if to_regprocedure('public.onagents_task_copies(uuid,jsonb)') is null then
    raise exception 'Install task_copy_control first';
  end if;
  foreach resource in array array[
    'public.groups'::regclass, 'public.group_members'::regclass,
    'public.group_events'::regclass, 'public.tasks'::regclass,
    'public.task_steps'::regclass, 'public.artifacts'::regclass,
    'public.agent_sessions'::regclass, 'public.agent_session_events'::regclass,
    'public.relay_envelopes'::regclass
  ] loop
    execute format('revoke insert, update, truncate on table %s from public, anon, authenticated, service_role', resource);
    foreach principal in array array['anon', 'authenticated', 'service_role'] loop
      -- Refuse to declare the transition complete if e.g. an inherited
      -- role or an unexpected column-specific grant keeps writes open.
      if has_any_column_privilege(principal, resource, 'INSERT,UPDATE')
          or has_table_privilege(principal, resource, 'TRUNCATE') then
        raise exception 'Unexpected write access remains on %', resource;
      end if;
    end loop;
  end loop;
  foreach rpc in array array[
    'public.coordinator_commit(jsonb)'::regprocedure,
    'public.coordinator_sweep_expired(integer)'::regprocedure
  ] loop
    execute format('revoke execute on function %s from public, anon, authenticated, service_role', rpc);
    foreach principal in array array['anon', 'authenticated', 'service_role'] loop
      if has_function_privilege(principal, rpc, 'EXECUTE') then
        raise exception 'Unexpected execute access remains on %', rpc;
      end if;
    end loop;
  end loop;
end
$migration$;
