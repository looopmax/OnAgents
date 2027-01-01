-- Run once as the Supabase project database admin with pg_cron installed.
-- Reapplying the same named job updates its schedule for this role.
-- To disable: select cron.unschedule('onagents-expire-pairing-hourly');
select cron.schedule('onagents-expire-pairing-hourly', '48 * * * *', $cleanup$
  with expired_invites as (
    delete from public.pairing_invites
    where expires_at <= floor(extract(epoch from now()))::bigint
    returning 1
  ), expired_signals as (
    delete from public.punch_signals
    where expires_at <= floor(extract(epoch from now()))::bigint
    returning 1
  )
  select (select count(*) from expired_invites) as invites_deleted,
         (select count(*) from expired_signals) as signals_deleted;
$cleanup$) as job_id;
