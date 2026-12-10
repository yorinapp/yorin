-- Setup sync (docs/setup-sync.md): repos, installed extensions and sources, media sources, novel plugins, Nuvio
-- providers, Stremio add-ons, server entries (no secrets) and source choices, one row per item, so a new device ends
-- up set up like the others. Row shape, keys, merge and apply rules: contracts/fixtures/sync/README.md, "Setup".
--
-- Additive: sync_push accepts p_changes.setup (older apps don't send it), sync_pull returns a `setup` array in the
-- same cursor scheme (older apps ignore it), and setup_pull lets an app that starts syncing setup on an account it
-- already syncs fetch the older setup rows once. Signatures, rules and output of everything else are unchanged.
-- Must be live before any app pushes setup rows. Tests: backend/yorin/tests/setup_test.sql (run.sh).
-- The CLI runs a migration's statements without a transaction of its own; this one is all-or-nothing.
begin;

-- ── Table ───────────────────────────────────────────────────────────────────────────────────
-- `kind` is the key's first segment. No list of kinds or formats here: rows of kinds a newer app adds must sync
-- through older servers unchanged. `data` is an object of at most 256 kB as JSON text.
create table public.setup_items (
  user_id uuid not null references auth.users (id) on delete cascade,
  setup_key text not null check (char_length(setup_key) between 1 and 1024),
  kind text not null check (char_length(kind) between 1 and 40 and position(':' in kind) = 0
    and (setup_key = kind or starts_with(setup_key, kind || ':'))),
  data jsonb not null default '{}' check (jsonb_typeof(data) = 'object' and octet_length(data::text) <= 262144),
  updated_at timestamptz not null,
  deleted boolean not null default false,
  rev bigint not null default nextval('public.sync_rev'),
  primary key (user_id, setup_key)
);
create index setup_items_rev on public.setup_items (user_id, rev);
alter table public.setup_items enable row level security;
-- Read-only through REST; writes only via sync_push and cleanup.
create policy "read own setup" on public.setup_items for select using (user_id = auth.uid());
revoke all on public.setup_items from anon;
revoke insert, update, delete, truncate on public.setup_items from authenticated;

-- ── sync_push ───────────────────────────────────────────────────────────────────────────────
-- Same as 20261203000003_progress_packed.sql plus the setup rows: counted in the 2000-row limit and the rate limits,
-- the library rule (the stored row stays unless the incoming updated_at is newer; a new key is stored even as a
-- tombstone), and a cap of 3000 rows per account, tombstones included.
create or replace function public.sync_push(p_changes jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  n integer := 0;
  c integer;
  added integer;
  rows_in integer;
  max_library constant integer := 20000;
  max_progress constant integer := 100000;
  max_categories constant integer := 1000;
  max_setup constant integer := 3000;
  chunk_size constant integer := 64;
begin
  if uid is null then raise exception 'not signed in'; end if;
  perform beta_require();
  rows_in := jsonb_array_length(coalesce(p_changes -> 'library', '[]')) + jsonb_array_length(coalesce(p_changes -> 'progress', '[]'))
     + jsonb_array_length(coalesce(p_changes -> 'categories', '[]')) + jsonb_array_length(coalesce(p_changes -> 'setup', '[]'));
  if rows_in > 2000 then
    raise exception 'too many rows (max 2000 per push)';
  end if;
  perform rate_limit_hit(uid::text, 'sync_push:minute', interval '1 minute', 60, 1, 'too many syncs');
  perform rate_limit_hit(uid::text, 'sync_push:hour', interval '1 hour', 1200, 1, 'too many syncs');
  perform rate_limit_hit(uid::text, 'sync_push_rows:hour', interval '1 hour', 300000, greatest(rows_in, 1), 'too much synced data');
  perform rate_limit_hit(uid::text, 'sync_push_rows:day', interval '1 day', 1000000, greatest(rows_in, 1), 'too much synced data');
  perform pg_advisory_xact_lock(hashtextextended(uid::text, 0));

  -- xmax = 0 marks a row this statement inserted (not updated).
  with w as (
    insert into library_items as t (user_id, item_key, kind, data, updated_at, deleted)
    select uid, r ->> 'item_key', r ->> 'kind', coalesce(r -> 'data', '{}'), (r ->> 'updated_at')::timestamptz,
           coalesce((r ->> 'deleted')::boolean, false)
    from jsonb_array_elements(coalesce(p_changes -> 'library', '[]')) r
    on conflict (user_id, item_key) do update
      set kind = excluded.kind, data = excluded.data, updated_at = excluded.updated_at,
          deleted = excluded.deleted, rev = nextval('public.sync_rev')
      where excluded.updated_at > t.updated_at
    returning (t.xmax = 0) as new_row)
  select count(*), count(*) filter (where new_row) into c, added from w;
  n := n + c;
  if added > 0 and (select count(*) from (select 1 from library_items where user_id = uid limit max_library + 1) x) > max_library then
    raise exception 'quota_exceeded: this account has reached the sync limit of % library titles', max_library
      using errcode = 'PT413', detail = 'quota_exceeded';
  end if;

  -- Progress. The old table's NOT NULL and length checks, with the same SQLSTATEs.
  if exists (select 1 from jsonb_array_elements(coalesce(p_changes -> 'progress', '[]')) r
             where r ->> 'item_key' is null or r ->> 'unit_key' is null or r ->> 'updated_at' is null) then
    raise exception 'progress rows need item_key, unit_key and updated_at' using errcode = '23502';
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_changes -> 'progress', '[]')) r
             where char_length(r ->> 'item_key') > 1024 or char_length(r ->> 'unit_key') > 1024) then
    raise exception 'progress keys are limited to 1024 characters' using errcode = '23514';
  end if;

  with inc as (
    -- One row per key: the copy that wins if the duplicates came one after the other.
    select distinct on (item_key, unit_key) *
    from (select r ->> 'item_key' as item_key, r ->> 'unit_key' as unit_key, coalesce(r -> 'data', '{}') as data,
                 (extract(epoch from (r ->> 'updated_at')::timestamptz) * 1000000)::bigint as us,
                 coalesce((r ->> 'deleted')::boolean, false) as del, o
          from jsonb_array_elements(coalesce(p_changes -> 'progress', '[]')) with ordinality x(r, o)) i
    order by item_key, unit_key, us desc, coalesce((data ->> 'position_ms')::numeric, 0) desc, o),
  cur as (
    -- The stored entries of the titles in this push.
    select p.item_key, p.chunk, e.v ->> 0 as unit_key, (e.v ->> 1)::bigint as us, (e.v -> 2)::boolean as del,
           e.v -> 3 as data, p.revs[e.o::int] as rev
    from progress_packed p
    cross join lateral jsonb_array_elements(p.entries) with ordinality e(v, o)
    where p.user_id = uid and p.item_key in (select item_key from inc)),
  tail as (
    -- Each title's last chunk and how full it is.
    select distinct on (item_key) item_key, chunk, cardinality(revs) as size
    from progress_packed
    where user_id = uid and item_key in (select item_key from inc)
    order by item_key, chunk desc),
  won as (
    select i.item_key, i.unit_key, i.us, i.del, i.data, i.o, c.chunk as old_chunk, c.unit_key is null as is_new
    from inc i
    left join cur c on c.item_key = i.item_key and c.unit_key = i.unit_key
    where c.unit_key is null
       or i.us > c.us
       or (i.us = c.us and coalesce((i.data ->> 'position_ms')::numeric, 0) > coalesce((c.data ->> 'position_ms')::numeric, 0))),
  slotted as (
    select w.item_key, w.unit_key, w.us, w.del, w.data, w.is_new, w.o,
           case when not w.is_new then w.old_chunk
                else (coalesce(t.chunk, 0)
                      + (coalesce(t.size, 0) + row_number() over (partition by w.item_key, w.is_new order by w.o) - 1)
                        / chunk_size)::smallint
           end as chunk
    from won w
    left join tail t on t.item_key = w.item_key),
  placed as (
    -- New revs in push order, as the old upsert gave them.
    select s.*, nextval('public.sync_rev') as rev from (select * from slotted order by o) s),
  merged as (
    -- The rewritten chunks: their untouched entries plus the winners.
    select c.item_key, c.chunk, c.unit_key, c.us, c.del, c.data, c.rev
    from cur c
    where exists (select 1 from placed p where p.item_key = c.item_key and p.chunk = c.chunk)
      and not exists (select 1 from placed p where p.item_key = c.item_key and p.unit_key = c.unit_key)
    union all
    select item_key, chunk, unit_key, us, del, data, rev from placed),
  written as (
    insert into progress_packed as t (user_id, item_key, chunk, rev, revs, entries)
    select uid, item_key, chunk, max(rev), array_agg(rev order by rev),
           jsonb_agg(jsonb_build_array(unit_key, us, del, data) order by rev)
    from merged
    group by item_key, chunk
    on conflict (user_id, item_key, chunk) do update
      set rev = excluded.rev, revs = excluded.revs, entries = excluded.entries
    returning 1)
  select count(*), count(*) filter (where is_new) into c, added from placed;
  n := n + c;
  if added > 0 and (select coalesce(sum(cardinality(revs)), 0) from progress_packed where user_id = uid) > max_progress then
    raise exception 'quota_exceeded: this account has reached the sync limit of % chapters and episodes', max_progress
      using errcode = 'PT413', detail = 'quota_exceeded';
  end if;

  with w as (
    insert into categories as t (user_id, category_key, data, updated_at, deleted)
    select uid, r ->> 'category_key', coalesce(r -> 'data', '{}'), (r ->> 'updated_at')::timestamptz,
           coalesce((r ->> 'deleted')::boolean, false)
    from jsonb_array_elements(coalesce(p_changes -> 'categories', '[]')) r
    on conflict (user_id, category_key) do update
      set data = excluded.data, updated_at = excluded.updated_at, deleted = excluded.deleted,
          rev = nextval('public.sync_rev')
      where excluded.updated_at > t.updated_at
    returning (t.xmax = 0) as new_row)
  select count(*), count(*) filter (where new_row) into c, added from w;
  n := n + c;
  if added > 0 and (select count(*) from (select 1 from categories where user_id = uid limit max_categories + 1) x) > max_categories then
    raise exception 'quota_exceeded: this account has reached the sync limit of % categories', max_categories
      using errcode = 'PT413', detail = 'quota_exceeded';
  end if;

  -- Setup rows (contracts/fixtures/sync/README.md, "Setup"): the library rule. `kind` defaults to the key's first
  -- segment; `data` that isn't an object is stored as {}. The same key twice in one push counts once: the newest
  -- copy, the first listed on a tie.
  with w as (
    insert into setup_items as t (user_id, setup_key, kind, data, updated_at, deleted)
    select distinct on (r ->> 'setup_key')
           uid, r ->> 'setup_key', coalesce(r ->> 'kind', split_part(r ->> 'setup_key', ':', 1)),
           case when jsonb_typeof(r -> 'data') = 'object' then r -> 'data' else '{}' end,
           (r ->> 'updated_at')::timestamptz, coalesce((r ->> 'deleted')::boolean, false)
    from jsonb_array_elements(coalesce(p_changes -> 'setup', '[]')) with ordinality x(r, o)
    order by r ->> 'setup_key', (r ->> 'updated_at')::timestamptz desc nulls last, o
    on conflict (user_id, setup_key) do update
      set kind = excluded.kind, data = excluded.data, updated_at = excluded.updated_at,
          deleted = excluded.deleted, rev = nextval('public.sync_rev')
      where excluded.updated_at > t.updated_at
    returning (t.xmax = 0) as new_row)
  select count(*), count(*) filter (where new_row) into c, added from w;
  n := n + c;
  if added > 0 and (select count(*) from (select 1 from setup_items where user_id = uid limit max_setup + 1) x) > max_setup then
    raise exception 'quota_exceeded: this account has reached the sync limit of % sources, extensions and other setup items', max_setup
      using errcode = 'PT413', detail = 'quota_exceeded';
  end if;

  return n;
end $$;


-- ── sync_pull ───────────────────────────────────────────────────────────────────────────────
-- Same as 20261203000003_progress_packed.sql plus `setup`: the first p_limit setup rows with rev > p_cursor, and the
-- cursor and `more` take that list into account like the other three.
create or replace function public.sync_pull(p_cursor bigint, p_limit integer default 1000) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  lim integer := least(greatest(p_limit, 1), 2000);
  lib jsonb; prog jsonb; cats jsonb; st jsonb;
  ptop bigint;
  top bigint;
  more boolean;
begin
  if uid is null then raise exception 'not signed in'; end if;
  perform beta_require();
  select coalesce(jsonb_agg(to_jsonb(x) order by x.rev), '[]') into lib from (
    select item_key, kind, data, updated_at, deleted, rev from library_items
    where user_id = uid and rev > p_cursor order by rev limit lim) x;

  select max(x) into ptop from (
    select x from progress_packed p cross join lateral unnest(p.revs) x
    where p.user_id = uid and p.rev > p_cursor and x > p_cursor
    order by x limit lim) s;
  select coalesce(jsonb_agg(jsonb_build_object(
           'item_key', p.item_key,
           'unit_key', e.v ->> 0,
           'data', e.v -> 3,
           'updated_at', timestamptz 'epoch' + (e.v ->> 1)::bigint * interval '1 microsecond',
           'deleted', e.v -> 2,
           'rev', p.revs[e.o::int]) order by p.revs[e.o::int]), '[]') into prog
  from progress_packed p
  cross join lateral jsonb_array_elements(p.entries) with ordinality e(v, o)
  where p.user_id = uid and p.rev > p_cursor
    and exists (select 1 from unnest(p.revs) x where x > p_cursor and x <= ptop)
    and p.revs[e.o::int] > p_cursor and p.revs[e.o::int] <= ptop;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.rev), '[]') into cats from (
    select category_key, data, updated_at, deleted, rev from categories
    where user_id = uid and rev > p_cursor order by rev limit lim) x;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.rev), '[]') into st from (
    select setup_key, kind, data, updated_at, deleted, rev from setup_items
    where user_id = uid and rev > p_cursor order by rev limit lim) x;
  -- The cursor may only move to the lowest "last rev" of a full page, so nothing is skipped.
  select least(
    coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(lib) e), 9223372036854775807),
    coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(prog) e), 9223372036854775807),
    coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(cats) e), 9223372036854775807),
    coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(st) e), 9223372036854775807)
  ) into top;
  more := jsonb_array_length(lib) = lim or jsonb_array_length(prog) = lim or jsonb_array_length(cats) = lim
    or jsonb_array_length(st) = lim;
  if not more then
    top := greatest(p_cursor,
      coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(lib) e), 0),
      coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(prog) e), 0),
      coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(cats) e), 0),
      coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(st) e), 0));
  else
    -- Rows above `top` in the shorter lists come again next page; clients upsert, so repeats are harmless.
    lib := (select coalesce(jsonb_agg(e), '[]') from jsonb_array_elements(lib) e where (e ->> 'rev')::bigint <= top);
    prog := (select coalesce(jsonb_agg(e), '[]') from jsonb_array_elements(prog) e where (e ->> 'rev')::bigint <= top);
    cats := (select coalesce(jsonb_agg(e), '[]') from jsonb_array_elements(cats) e where (e ->> 'rev')::bigint <= top);
    st := (select coalesce(jsonb_agg(e), '[]') from jsonb_array_elements(st) e where (e ->> 'rev')::bigint <= top);
  end if;
  return jsonb_build_object('library', lib, 'progress', prog, 'categories', cats, 'setup', st, 'cursor', top, 'more', more,
                            'server_time', now());
end $$;


-- ── setup_pull ──────────────────────────────────────────────────────────────────────────────
-- Only the setup rows, paged like sync_pull ({setup, cursor, more, server_time}). An app walks it from 0 once when
-- it starts syncing setup on an account whose sync_pull cursor is already past older setup rows (the first build
-- with setup sync, or the setting turned back on), then carries on with sync_pull.
create or replace function public.setup_pull(p_cursor bigint, p_limit integer default 1000) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  lim integer := least(greatest(p_limit, 1), 2000);
  st jsonb;
  n integer;
begin
  if uid is null then raise exception 'not signed in'; end if;
  perform beta_require();
  select coalesce(jsonb_agg(to_jsonb(x) order by x.rev), '[]') into st from (
    select setup_key, kind, data, updated_at, deleted, rev from setup_items
    where user_id = uid and rev > p_cursor order by rev limit lim) x;
  n := jsonb_array_length(st);
  return jsonb_build_object('setup', st,
    'cursor', greatest(p_cursor, coalesce((select max((e ->> 'rev')::bigint) from jsonb_array_elements(st) e), 0)),
    'more', n = lim, 'server_time', now());
end $$;
revoke all on function public.setup_pull(bigint, integer) from public, anon;
grant execute on function public.setup_pull(bigint, integer) to authenticated;

-- ── Daily cleanup ───────────────────────────────────────────────────────────────────────────
-- Same as 20261203000003_progress_packed.sql plus setup tombstones, kept 90 days like the others.
create or replace function public.cleanup() returns void
language plpgsql security definer set search_path = public as $$
declare
  cutoff bigint := (extract(epoch from now() - interval '90 days') * 1000000)::bigint;
  u uuid;
begin
  -- QR logins live 5 minutes; keep an hour for support.
  delete from device_logins where expires_at < now() - interval '1 hour';
  -- Tombstones are kept 90 days so an offline device can't bring deleted items back.
  delete from library_items where deleted and updated_at < now() - interval '90 days';
  for u in
    select distinct p.user_id from progress_packed p
    where exists (select 1 from jsonb_array_elements(p.entries) e where (e -> 2)::boolean and (e ->> 1)::bigint < cutoff)
  loop
    perform pg_advisory_xact_lock(hashtextextended(u::text, 0));
    delete from progress_packed p
    where p.user_id = u
      and not exists (select 1 from jsonb_array_elements(p.entries) e where not ((e -> 2)::boolean and (e ->> 1)::bigint < cutoff));
    update progress_packed p
    set (rev, revs, entries) = (
      select max(p.revs[e.o::int]), array_agg(p.revs[e.o::int] order by e.o), jsonb_agg(e.v order by e.o)
      from jsonb_array_elements(p.entries) with ordinality e(v, o)
      where not ((e.v -> 2)::boolean and (e.v ->> 1)::bigint < cutoff))
    where p.user_id = u
      and exists (select 1 from jsonb_array_elements(p.entries) e where (e -> 2)::boolean and (e ->> 1)::bigint < cutoff);
  end loop;
  delete from categories where deleted and updated_at < now() - interval '90 days';
  delete from setup_items where deleted and updated_at < now() - interval '90 days';
  -- Seen recommendations after a year, the feed after 180 days.
  delete from recommendations where seen and created_at < now() - interval '365 days';
  delete from activity where created_at < now() - interval '180 days';
  -- Rate-limit windows (the longest is a day).
  delete from rate_limits where window_start < now() - interval '2 days';
end $$;
revoke all on function public.cleanup() from public, anon, authenticated;

commit;
