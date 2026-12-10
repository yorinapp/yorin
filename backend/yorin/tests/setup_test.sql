-- Checks for 20261209000001_setup_items.sql (setup sync). Each block raises on failure and prints "ok: …".
-- Run with: psql -v cases="$(cat contracts/fixtures/sync/setup-merge-cases.json)" -f setup_test.sql
-- Needs the waitlisted user d (run.sh creates it); creates its own users s1…s4 and one per merge case.
\set QUIET on
\set ON_ERROR_STOP on
\pset tuples_only on
\pset format unaligned

create function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', u, false); delete from public.rate_limits; $$;
create function pg_temp.srow(k text, ts text, d jsonb default '{}', del boolean default false) returns jsonb
language sql as $$ select jsonb_build_object('setup_key', k, 'kind', split_part(k, ':', 1), 'updated_at', ts, 'data', d, 'deleted', del) $$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000005a1', 's1@test'), ('00000000-0000-0000-0000-0000000005a2', 's2@test'),
  ('00000000-0000-0000-0000-0000000005a3', 's3@test'), ('00000000-0000-0000-0000-0000000005a4', 's4@test');
update beta_access set status = 'approved' where user_id in ('00000000-0000-0000-0000-0000000005a1',
  '00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-0000000005a3', '00000000-0000-0000-0000-0000000005a4');

-- ── 1. setup-merge-cases.json through sync_push (cases without first_sync; that rule is the client's) ──
create temp table cases as select (:'cases')::jsonb -> 'cases' as c;
create temp table out (name text, expect text, got text);
do $$
declare
  k jsonb; u uuid; g text; stored jsonb;
begin
  for k in select e from cases, jsonb_array_elements(c) e where not coalesce((e ->> 'first_sync')::boolean, false) loop
    insert into auth.users (email) values ('setup: ' || (k ->> 'name')) returning id into u;
    update beta_access set status = 'approved' where user_id = u;
    perform pg_temp.as_user(u::text);
    if k -> 'local' <> 'null' then
      perform sync_push(jsonb_build_object('setup', jsonb_build_array(k -> 'local')));
    end if;
    perform sync_push(jsonb_build_object('setup', jsonb_build_array(k -> 'incoming')));
    stored := (select jsonb_build_object('kind', kind, 'data', data, 'updated_at', updated_at, 'deleted', deleted)
               from setup_items where user_id = u);
    g := case
      when stored is null then 'none'
      when stored = jsonb_build_object('kind', k -> 'incoming' ->> 'kind', 'data', k -> 'incoming' -> 'data',
             'updated_at', (k -> 'incoming' ->> 'updated_at')::timestamptz, 'deleted', (k -> 'incoming' ->> 'deleted')::boolean) then 'incoming'
      when k -> 'local' <> 'null' and stored = jsonb_build_object('kind', k -> 'local' ->> 'kind', 'data', k -> 'local' -> 'data',
             'updated_at', (k -> 'local' ->> 'updated_at')::timestamptz, 'deleted', (k -> 'local' ->> 'deleted')::boolean) then 'local'
      else 'other' end;
    -- The server keeps a tombstone that has no stored row (other devices ignore it), as in merge_cases.sql.
    insert into out values (k ->> 'name', case when k -> 'local' = 'null' then 'incoming' else k ->> 'expect' end, g);
  end loop;
  if exists (select 1 from out where out.expect <> out.got) then
    raise exception 'setup merge cases failed: %', (select string_agg(out.name || ' (kept ' || out.got || ')', '; ') from out where out.expect <> out.got);
  end if;
  raise notice 'ok: setup-merge-cases.json: %/% server cases', (select count(*) from out), (select count(*) from out);
end $$;

-- ── 2. Old clients: pushes without `setup` and pulls work as before; `setup` is one more array ──
do $$
declare r jsonb; n int;
begin
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
  n := sync_push(jsonb_build_object(
    'library', jsonb_build_array(jsonb_build_object('item_key', 'manga:1:/s/a', 'kind', 'manga', 'data', '{"title": "A"}', 'updated_at', '2026-12-01T10:00:00Z')),
    'categories', jsonb_build_array(jsonb_build_object('category_key', 'manga:s', 'data', '{"name": "S"}', 'updated_at', '2026-12-01T10:00:00Z'))));
  if n <> 2 then raise exception 'old push changed % rows', n; end if;
  r := sync_pull(0, 1000);
  if r -> 'setup' <> '[]' or jsonb_array_length(r -> 'library') <> 1 or jsonb_array_length(r -> 'categories') <> 1
     or r -> 'more' <> 'false' or not (r ? 'cursor' and r ? 'server_time' and r ? 'progress') then
    raise exception 'old pull shape: %', r;
  end if;
  raise notice 'ok: a push without setup and the pull of an account without setup rows are as before (setup: [])';
end $$;

-- ── 3. Push and pull setup rows; kind from the key; non-object data; paging across all four lists ──
do $$
declare r jsonb; c bigint := 0; seen jsonb := '[]'; lib int := 0; pages int := 0;
begin
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
  perform sync_push(jsonb_build_object('setup', (
    select jsonb_agg(pg_temp.srow('ext:yorin-js:en.s' || i, '2026-12-01T10:00:00Z', jsonb_build_object('name', 'S' || i))) from generate_series(1, 7) i)
    || jsonb_build_array(
      jsonb_build_object('setup_key', 'langs', 'updated_at', '2026-12-01T10:00:00Z', 'data', '{"codes": ["en"]}'),
      jsonb_build_object('setup_key', 'source:42', 'updated_at', '2026-12-01T10:00:00Z', 'data', 'null'::jsonb, 'deleted', true))));
  if (select kind from setup_items where user_id = auth.uid() and setup_key = 'langs') <> 'langs'
     or (select data from setup_items where user_id = auth.uid() and setup_key = 'source:42') <> '{}' then
    raise exception 'kind default or data default';
  end if;
  perform sync_push(jsonb_build_object('library', (
    select jsonb_agg(jsonb_build_object('item_key', 'manga:1:/s/' || i, 'kind', 'manga', 'data', '{}', 'updated_at', '2026-12-01T10:00:00Z')) from generate_series(1, 4) i)));
  -- walk with pages of 2
  loop
    r := sync_pull(c, 2);
    pages := pages + 1;
    if (r ->> 'cursor')::bigint < c then raise exception 'cursor went back'; end if;
    seen := seen || (select coalesce(jsonb_agg(e -> 'setup_key'), '[]') from jsonb_array_elements(r -> 'setup') e);
    lib := lib + jsonb_array_length(r -> 'library');
    c := (r ->> 'cursor')::bigint;
    exit when not (r ->> 'more')::boolean;
    if pages > 100 then raise exception 'no end'; end if;
  end loop;
  if (select count(distinct e) from jsonb_array_elements(seen) e) <> 9 or lib < 5 then
    raise exception 'walk saw % setup keys, % library rows', (select count(distinct e) from jsonb_array_elements(seen) e), lib;
  end if;
  if (select count(*) from jsonb_array_elements(sync_pull(c, 1000) -> 'setup')) <> 0 then raise exception 'rows after the end'; end if;
  raise notice 'ok: setup rows push and pull; kind defaults to the key''s first segment; paging over library and setup (pages of 2) sees every row';
end $$;

-- ── 4. setup_pull: only setup rows, paged, from 0 even when sync_pull's cursor is past them ──
do $$
declare r jsonb; c bigint := 0; n int := 0; pages int := 0;
begin
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a1');
  loop
    r := setup_pull(c, 4);
    pages := pages + 1;
    if r ? 'library' or r ? 'progress' or not (r ? 'server_time') then raise exception 'setup_pull shape %', r; end if;
    n := n + jsonb_array_length(r -> 'setup');
    c := (r ->> 'cursor')::bigint;
    exit when not (r ->> 'more')::boolean;
    if pages > 100 then raise exception 'no end'; end if;
  end loop;
  if n <> 9 or pages <> 3 then raise exception 'setup_pull: % rows in % pages', n, pages; end if;
  raise notice 'ok: setup_pull walks the setup rows only (9 rows, pages of 4)';
end $$;

-- ── 5. Invalid rows are refused; the 2000-row push limit counts setup rows ──
do $$
begin
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
  begin perform sync_push(jsonb_build_object('setup', jsonb_build_array(jsonb_build_object(
      'setup_key', 'ext:yorin-js:x', 'kind', 'repo', 'updated_at', '2026-12-01T10:00:00Z'))));
    raise exception 'kind mismatch accepted';
  exception when check_violation then null; end;
  begin perform sync_push(jsonb_build_object('setup', jsonb_build_array(pg_temp.srow('addon:stremio:https://big.example.org/manifest.json',
      '2026-12-01T10:00:00Z', jsonb_build_object('manifest_json', repeat('x', 262144))))));
    raise exception 'oversized data accepted';
  exception when check_violation then null; end;
  begin perform sync_push(jsonb_build_object('setup', jsonb_build_array(jsonb_build_object('setup_key', 'langs', 'data', '{}'))));
    raise exception 'row without updated_at accepted';
  exception when not_null_violation then null; end;
  begin perform sync_push(jsonb_build_object(
      'library', (select jsonb_agg(jsonb_build_object('item_key', 'manga:1:/l/' || i, 'kind', 'manga', 'updated_at', '2026-12-01T10:00:00Z')) from generate_series(1, 1500) i),
      'setup', (select jsonb_agg(pg_temp.srow('source:' || i, '2026-12-01T10:00:00Z')) from generate_series(1, 501) i)));
    raise exception '2001 rows accepted';
  exception when raise_exception then
    if sqlerrm not like 'too many rows%' then raise; end if;
  end;
  if exists (select 1 from setup_items where user_id = auth.uid()) or exists (select 1 from library_items where user_id = auth.uid()) then
    raise exception 'a refused push left rows';
  end if;
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
  if sync_push(jsonb_build_object('setup', jsonb_build_array(
       pg_temp.srow('langs', '2026-12-01T10:00:00Z', '{"codes": ["en"]}'),
       pg_temp.srow('langs', '2026-12-01T10:00:05Z', '{"codes": ["ja"]}'),
       pg_temp.srow('langs', '2026-12-01T10:00:05Z', '{"codes": ["fr"]}')))) <> 1
     or (select data from setup_items where user_id = auth.uid()) <> '{"codes": ["ja"]}' then
    raise exception 'duplicate keys in one push';
  end if;
  delete from setup_items where user_id = auth.uid();
  raise notice 'ok: kind not matching the key, data over 256 kB and missing updated_at refused; 1500 library + 501 setup rows is over the 2000-row limit; one key twice in a push keeps the newest (first on a tie)';
end $$;

-- ── 6. Cap: 3,000 setup rows, tombstones included; updates at the cap still go through ──
do $$
declare st text;
begin
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
  perform sync_push(jsonb_build_object('setup', (select jsonb_agg(pg_temp.srow('source:' || i, '2026-12-01T10:00:00Z', '{}', i % 10 = 0)) from generate_series(1, 2000) i)));
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
  perform sync_push(jsonb_build_object('setup', (select jsonb_agg(pg_temp.srow('source:' || i, '2026-12-01T10:00:00Z')) from generate_series(2001, 3000) i)));
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
  begin
    perform sync_push(jsonb_build_object('setup', jsonb_build_array(pg_temp.srow('source:3001', '2026-12-01T10:00:00Z'))));
    raise exception 'cap not enforced';
  exception when sqlstate 'PT413' then get stacked diagnostics st = pg_exception_detail; end;
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
  if sync_push(jsonb_build_object('setup', jsonb_build_array(pg_temp.srow('source:1', '2026-12-02T10:00:00Z', '{"pinned": true}')))) <> 1
     or st <> 'quota_exceeded' or (select count(*) from setup_items where user_id = auth.uid()) <> 3000 then
    raise exception 'cap: %', st;
  end if;
  -- the other tables' caps are untouched by setup rows
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000005a3');
  if sync_push(jsonb_build_object('library', jsonb_build_array(jsonb_build_object('item_key', 'manga:1:/cap', 'kind', 'manga', 'updated_at', '2026-12-01T10:00:00Z')))) <> 1 then
    raise exception 'library blocked by the setup cap';
  end if;
  raise notice 'ok: cap (3,000 setup rows accepted, one more refused with PT413 quota_exceeded, updates at the cap work, library unaffected)';
end $$;

-- ── 7. Beta gate on setup_pull and setup pushes ──
do $$
declare d text;
begin
  perform pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
  begin perform setup_pull(0, 10); raise exception 'setup_pull not gated';
  exception when sqlstate 'PT403' then get stacked diagnostics d = pg_exception_detail; end;
  if d <> 'beta_waitlist' then raise exception 'gate detail %', d; end if;
  begin perform sync_push(jsonb_build_object('setup', jsonb_build_array(pg_temp.srow('langs', '2026-12-01T10:00:00Z'))));
    raise exception 'setup push not gated';
  exception when sqlstate 'PT403' then null; end;
  if exists (select 1 from setup_items where user_id = auth.uid()) then raise exception 'gated push wrote'; end if;
  raise notice 'ok: beta gate on setup_pull and setup pushes';
end $$;

-- ── 8. Access: RLS, no direct writes, no anon ──
select pg_temp.as_user('00000000-0000-0000-0000-0000000005a2');
set role authenticated;
do $$
begin
  if exists (select 1 from setup_items) then raise exception 'RLS: s2 reads others'' setup rows'; end if;
  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000005a1', false);
  if (select count(*) from setup_items) <> 9 or exists (select 1 from setup_items where user_id <> auth.uid()) then
    raise exception 'RLS: own rows';
  end if;
  begin insert into setup_items (user_id, setup_key, kind, updated_at) values (auth.uid(), 'langs', 'langs', now());
    raise exception 'direct insert allowed';
  exception when insufficient_privilege then null; end;
  begin update setup_items set deleted = true; raise exception 'direct update allowed';
  exception when insufficient_privilege then null; end;
  if setup_pull(0, 1000) -> 'setup' = '[]' then raise exception 'setup_pull as authenticated'; end if;
  raise notice 'ok: clients read only their own setup rows; no direct writes; setup_pull runs as authenticated';
end $$;
reset role;
set role anon;
do $$ begin
  begin perform 1 from setup_items limit 1; raise exception 'anon reads setup_items';
  exception when insufficient_privilege then null; end;
  begin perform setup_pull(0, 10); raise exception 'anon runs setup_pull';
  exception when insufficient_privilege then null; end;
  raise notice 'ok: anon reads nothing and cannot call setup_pull';
end $$;
reset role;

-- ── 9. Cleanup keeps tombstones 90 days; account deletion takes the rows ──
do $$
begin
  insert into setup_items (user_id, setup_key, kind, data, updated_at, deleted) values
    ('00000000-0000-0000-0000-0000000005a4', 'ext:yorin-js:old', 'ext', '{}', now() - interval '91 days', true),
    ('00000000-0000-0000-0000-0000000005a4', 'ext:yorin-js:recent', 'ext', '{}', now() - interval '89 days', true),
    ('00000000-0000-0000-0000-0000000005a4', 'ext:yorin-js:live', 'ext', '{}', now() - interval '400 days', false);
  perform public.cleanup();
  if (select string_agg(setup_key, ',' order by setup_key) from setup_items where user_id = '00000000-0000-0000-0000-0000000005a4')
     <> 'ext:yorin-js:live,ext:yorin-js:recent' then
    raise exception 'cleanup';
  end if;
  delete from auth.users where id = '00000000-0000-0000-0000-0000000005a4';
  if exists (select 1 from setup_items where user_id = '00000000-0000-0000-0000-0000000005a4') then raise exception 'cascade'; end if;
  raise notice 'ok: cleanup removes setup tombstones after 90 days, keeps newer ones and live rows; account deletion cascades';
end $$;
