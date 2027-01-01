-- The row remains authoritative. Broadcast only a wake-up hint, never its body.
do $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null
      or to_regprocedure('realtime.topic()') is null
      or not exists (
        select from pg_catalog.pg_class where oid = to_regclass('realtime.messages')
        and relrowsecurity and has_table_privilege('authenticated', oid, 'select')
        and has_table_privilege('authenticated', oid, 'insert')
        and has_schema_privilege('authenticated', relnamespace, 'usage')
      ) then
    raise exception 'Enable Supabase Realtime and its message RLS before installing signal notifications';
  end if;
end $$;

create or replace function public.onagents_notify_signal()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform realtime.send(
    jsonb_build_object('to_cert', new.to_cert),
    'signal', 'oa-signal:' || new.user_id::text, true
  );
  return new;
exception when others then
  -- Realtime maintenance must not roll back an otherwise valid signal.
  raise warning 'OnAgents signal notification unavailable (%)', sqlstate;
  return new;
end $$;
revoke all on function public.onagents_notify_signal() from public, anon, authenticated, service_role;

drop trigger if exists onagents_notify_signal on public.punch_signals;
create trigger onagents_notify_signal after insert on public.punch_signals
for each row execute function public.onagents_notify_signal();

create or replace function public.onagents_signal_ready()
returns boolean language sql stable security invoker set search_path = '' as $$
  select public.onagents_github_session() and exists (
    select from pg_catalog.pg_trigger
    where tgrelid = 'public.punch_signals'::regclass
      and tgname = 'onagents_notify_signal' and tgtype = 5 and tgenabled = 'O'
      and tgqual is null and tgfoid = 'public.onagents_notify_signal()'::regprocedure
  );
$$;
revoke all on function public.onagents_signal_ready() from public, anon, service_role;
grant execute on function public.onagents_signal_ready() to authenticated;

-- Authorize the requested channel and the actual row. Never rely on event or
-- payload fields: Realtime's authorization probe inserts neither of them.
drop policy if exists oa_signal_read on realtime.messages;
create policy oa_signal_read on realtime.messages for select to authenticated
using (topic = 'oa-signal:' || auth.uid()::text and topic = realtime.topic()
       and extension in ('broadcast', 'presence') and public.onagents_signal_ready());

-- Additional permissive policies cannot grant cross-account access to this
-- namespace or let a client forge a database wake-up.
drop policy if exists oa_signal_scope on realtime.messages;
create policy oa_signal_scope on realtime.messages as restrictive for select to authenticated
using (topic not like 'oa-signal:%' or
       (topic = 'oa-signal:' || auth.uid()::text and topic = realtime.topic()
        and extension in ('broadcast', 'presence') and public.onagents_signal_ready()));
drop policy if exists oa_signal_no_anon on realtime.messages;
create policy oa_signal_no_anon on realtime.messages as restrictive for all to anon
using (topic not like 'oa-signal:%') with check (topic not like 'oa-signal:%');
-- Presence is ephemeral. It conveys no authority to write signal rows.
drop policy if exists oa_signal_presence on realtime.messages;
create policy oa_signal_presence on realtime.messages for insert to authenticated
with check (topic = 'oa-signal:' || auth.uid()::text and topic = realtime.topic()
            and extension = 'presence' and public.onagents_signal_ready());
drop policy if exists oa_signal_no_publish on realtime.messages;
create policy oa_signal_no_publish on realtime.messages as restrictive for insert to authenticated
with check (topic not like 'oa-signal:%' or
            (topic = 'oa-signal:' || auth.uid()::text and topic = realtime.topic()
             and extension = 'presence' and public.onagents_signal_ready()));
