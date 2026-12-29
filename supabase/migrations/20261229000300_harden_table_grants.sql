-- Explicit table-level grants: Supabase default privileges grant ALL on new
-- public tables to anon/authenticated, so revoke first and grant least privilege.
-- RLS remains the row-level guard on top of these privileges. Idempotent.

revoke all on public.profiles, public.devices, public.pairing_invites, public.punch_signals,
  public.agents, public.groups, public.group_members, public.group_events, public.tasks,
  public.task_steps, public.artifacts from anon, authenticated;

grant select, insert, update on public.profiles to authenticated;
grant select, insert, update, delete on public.devices to authenticated;
grant select, insert, update, delete on public.pairing_invites to authenticated;
grant select, insert, delete on public.punch_signals to authenticated;
grant select, insert, update, delete on public.agents to authenticated;
grant select, insert, update, delete on public.groups to authenticated;
grant select, insert, update, delete on public.group_members to authenticated;
grant select, insert on public.group_events to authenticated;
grant select, insert, update, delete on public.tasks to authenticated;
grant select, insert, update, delete on public.task_steps to authenticated;
grant select, insert, update, delete on public.artifacts to authenticated;

revoke all on sequence public.punch_signals_id_seq, public.group_events_id_seq from anon;
grant usage on sequence public.punch_signals_id_seq, public.group_events_id_seq to authenticated;
