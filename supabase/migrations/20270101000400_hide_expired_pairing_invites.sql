-- Legacy clients fetch every unconsumed invitation. Hide expired rows before
-- pagination, while retaining them for maintenance and service-role reads.
drop policy if exists oa_invites_unexpired on public.pairing_invites;
create policy oa_invites_unexpired on public.pairing_invites
  as restrictive for select to authenticated
  using (expires_at > floor(extract(epoch from now()))::bigint);
