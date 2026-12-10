-- Checks for 20261208000001_now_playing.sql (Continue on). Each block raises on failure and prints "ok: …".
\set ON_ERROR_STOP on
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'np-a@test'), ('00000000-0000-0000-0000-0000000000b1', 'np-b@test');
update beta_access set status = 'approved' where user_id in
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000b1');
insert into devices (id, user_id, name, platform) values
  ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000000a1', 'iPhone', 'ios'),
  ('00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-0000000000a1', 'Living room TV', 'tv'),
  ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000000b1', 'Pixel', 'android');

set role authenticated;
do $$
declare d text; n int;
begin
  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
  perform now_playing_set('00000000-0000-0000-0000-00000000a001',
    '{"kind":"media","itemKey":"media:x","title":"Frieren","unitKey":"ep:4","position":1421000,"length":1450000,"state":"playing"}');
  perform now_playing_set('00000000-0000-0000-0000-00000000a001',
    '{"kind":"media","itemKey":"media:x","title":"Frieren","unitKey":"ep:4","position":1421500,"length":1450000,"state":"paused"}');
  select count(*) into n from now_playing;
  if n <> 1 or (select data ->> 'state' from now_playing) <> 'paused' then raise exception 'upsert: % rows', n; end if;
  -- someone else's device, bad state, too big, not an object
  begin perform now_playing_set('00000000-0000-0000-0000-00000000b001', '{"state":"paused"}');
    raise exception 'foreign device accepted'; exception when sqlstate 'P0002' then null; end;
  begin perform now_playing_set('00000000-0000-0000-0000-00000000a001', '{"state":"stopped"}');
    raise exception 'bad state accepted'; exception when sqlstate '22023' then null; end;
  begin perform now_playing_set('00000000-0000-0000-0000-00000000a001',
      jsonb_build_object('state', 'paused', 'pad', repeat('x', 5000)));
    raise exception 'oversized accepted'; exception when sqlstate '22023' then null; end;
  begin perform now_playing_set('00000000-0000-0000-0000-00000000a001', '[1]');
    raise exception 'array accepted'; exception when sqlstate '22023' then null; end;
  raise notice 'ok: set upserts one row per device; foreign device, bad state, >4 kB and non-objects refused';

  -- B sees nothing of A, cannot clear A's row, cannot write directly
  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  if exists (select 1 from now_playing) then raise exception 'RLS: B reads A'; end if;
  perform now_playing_clear('00000000-0000-0000-0000-00000000a001');
  begin insert into now_playing (device_id, user_id, data) values
      ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000000b1', '{}');
    raise exception 'direct insert allowed'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
  if (select count(*) from now_playing) <> 1 then raise exception 'B cleared A''s row'; end if;
  raise notice 'ok: RLS (only the owner reads), clear only touches own rows, no direct writes';

  -- topic policy: A may read only now_playing:A
  perform set_config('realtime.topic', 'now_playing:00000000-0000-0000-0000-0000000000a1', true);
  select count(*) into n from realtime.messages where topic = realtime.topic();
  if n <> 2 then raise exception 'A sees % of its 2 broadcasts', n; end if;
  if (select payload -> 'data' ->> 'state' from realtime.messages where topic = realtime.topic() order by id desc limit 1) <> 'paused'
    then raise exception 'broadcast payload'; end if;
  perform set_config('realtime.topic', 'now_playing:00000000-0000-0000-0000-0000000000b1', true);
  if exists (select 1 from realtime.messages) then raise exception 'A can join B''s topic'; end if;
  raise notice 'ok: each set broadcasts `set` on the owner''s private topic; other topics are closed';

  perform now_playing_clear('00000000-0000-0000-0000-00000000a001');
  if exists (select 1 from now_playing) then raise exception 'clear'; end if;
  perform set_config('realtime.topic', 'now_playing:00000000-0000-0000-0000-0000000000a1', true);
  if (select event from realtime.messages order by id desc limit 1) <> 'clear' then raise exception 'no clear event'; end if;
  raise notice 'ok: clear deletes the row and broadcasts `clear`';

  -- two sets above counted; failed calls roll their count back
  n := 0;
  loop
    begin perform now_playing_set('00000000-0000-0000-0000-00000000a002', '{"state":"playing"}');
    exception when sqlstate 'PT429' then exit; end;
    n := n + 1;
    if n > 100 then raise exception 'rate limit missing'; end if;
  end loop;
  if n <> 58 then raise exception 'rate limit after % sets, expected 58 more', n; end if;
  raise notice 'ok: rate limit (61st set in a minute per account is PT429)';
end $$;
reset role;

do $$ begin
  delete from devices where id = '00000000-0000-0000-0000-00000000a002';
  if exists (select 1 from now_playing) then raise exception 'device delete did not cascade'; end if;
  insert into now_playing (device_id, user_id, data, at) values
    ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000000b1', '{"state":"paused"}', now() - interval '31 days');
  delete from public.now_playing where at < now() - interval '30 days';
  if exists (select 1 from now_playing) then raise exception 'retention'; end if;
  raise notice 'ok: rows go with their device; the 30-day cleanup statement removes old rows';
end $$;
