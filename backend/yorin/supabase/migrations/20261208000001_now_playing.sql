-- Continue on (docs/continue-on.md): one "now playing" row per signed-in device, so the user's other devices can
-- show what it is watching or reading and resume there. Rows are the owner's only, never part of sync_pull or
-- backups, and expire after 30 days. Changes reach the owner's open apps as a Realtime broadcast on the private
-- topic `now_playing:<user id>` (a trigger sends it), so other accounts never see them; apps also read the rows
-- once on start and resume through REST.
--
-- Record shape (`data`): contracts/fixtures/sync/README.md, "Now playing (Continue on)".

create table public.now_playing (
  device_id uuid primary key references public.devices (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  data jsonb not null,
  at timestamptz not null default now()
);
create index now_playing_user on public.now_playing (user_id);
alter table public.now_playing enable row level security;
-- Read-only through REST; writes only through the functions below.
create policy "read own now playing" on public.now_playing for select using (user_id = auth.uid());
revoke all on public.now_playing from anon;
revoke insert, update, delete, truncate on public.now_playing from authenticated;

-- ── Writes ──────────────────────────────────────────────────────────────────────────────────
-- Publishes this device's record. The server stamps `at` (apps correct their clock with the offset taken at
-- sign-in). Apps call it on play, pause, seek, unit change and stop, and every 60 s while playing; reading at most
-- every 15 s. The limit allows that with room for several devices.
create or replace function public.now_playing_set(p_device uuid, p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
begin
  perform public.beta_require();
  perform public.rate_limit_hit(me::text, 'now_playing:minute', interval '1 minute', 60, 1, 'now playing');
  if jsonb_typeof(p_data) is distinct from 'object' or pg_column_size(p_data) > 4096 then
    raise exception 'invalid: now playing data must be a JSON object of at most 4 kB' using errcode = '22023';
  end if;
  if coalesce(p_data ->> 'state', '') not in ('playing', 'paused', 'finished') then
    raise exception 'invalid: state must be playing, paused or finished' using errcode = '22023';
  end if;
  if not exists (select 1 from devices where id = p_device and user_id = me) then
    raise exception 'unknown_device: register this device first' using errcode = 'P0002';
  end if;
  insert into now_playing (device_id, user_id, data, at) values (p_device, me, p_data, now())
  on conflict (device_id) do update set data = excluded.data, at = excluded.at;
end $$;

-- Removes this device's record (the "Share what I'm playing" setting turned off, or sign-out).
create or replace function public.now_playing_clear(p_device uuid) returns void
language sql security definer set search_path = public as $$
  delete from now_playing where device_id = p_device and user_id = auth.uid();
$$;

revoke all on function public.now_playing_set(uuid, jsonb) from public, anon;
revoke all on function public.now_playing_clear(uuid) from public, anon;
grant execute on function public.now_playing_set(uuid, jsonb) to authenticated;
grant execute on function public.now_playing_clear(uuid) to authenticated;

-- ── Realtime ────────────────────────────────────────────────────────────────────────────────
-- Event `set`: {device_id, data, at (epoch ms)}; event `clear`: {device_id}. Deletes by cleanup and device or
-- account removal send `clear` too.
create or replace function public.now_playing_broadcast() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    perform realtime.send(jsonb_build_object('device_id', old.device_id), 'clear',
      'now_playing:' || old.user_id::text, true);
    return old;
  end if;
  perform realtime.send(
    jsonb_build_object('device_id', new.device_id, 'data', new.data,
      'at', (extract(epoch from new.at) * 1000)::bigint),
    'set', 'now_playing:' || new.user_id::text, true);
  return new;
end $$;
revoke all on function public.now_playing_broadcast() from public, anon, authenticated;

create trigger now_playing_broadcast after insert or update or delete on public.now_playing
  for each row execute function public.now_playing_broadcast();

-- Only the owner may join their private topic.
create policy "own now playing topic" on realtime.messages for select to authenticated
  using (realtime.topic() = 'now_playing:' || auth.uid()::text and extension = 'broadcast');

-- ── Retention ───────────────────────────────────────────────────────────────────────────────
select cron.schedule('yorin-now-playing-cleanup', '27 3 * * *',
  $$delete from public.now_playing where at < now() - interval '30 days'$$);
