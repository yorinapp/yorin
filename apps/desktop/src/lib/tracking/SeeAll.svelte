<script lang="ts">
  import { untrack } from 'svelte';
  import { SvelteURLSearchParams } from 'svelte/reactivity';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import DiscoverPoster from './DiscoverPoster.svelte';
  import FilterMenu from './FilterMenu.svelte';
  import { trackingApi } from './index';
  import { cardKey } from './see-all';
  import type { DiscoverCard, SeeAllFilters, SeeAllInfo } from './types';

  /** One row's full list as a poster grid that loads as you scroll, with the filters its source can do. */
  const params = $derived(page.url.searchParams);
  const row = $derived(params.get('row') ?? '');
  const mode = $derived(params.get('mode') ?? 'movies');
  const fromHome = $derived(params.get('from') === 'home');
  const num = (v: string | null) => (v ? Number(v) : null);
  const filters = $derived<SeeAllFilters>({
    sort: params.get('sort'),
    kind: params.get('kind'),
    year: num(params.get('year')),
    decade: num(params.get('decade')),
    genre: params.get('genre'),
    season: params.get('season'),
    format: params.get('format'),
    custom: params.has('custom'),
  });
  /** Everything the list depends on: a change starts it again. */
  const listKey = $derived(JSON.stringify([mode, row, filters]));

  let info = $state.raw<SeeAllInfo | null>(null);
  let items = $state.raw<DiscoverCard[]>([]);
  let loading = $state(false);
  let more = $state(true);
  let failed = $state(false);
  let pages = 0;
  let received = 0;
  /** Bumped on every restart, so a late answer for older filters is dropped. */
  let run = 0;

  async function loadInfo() {
    const [m, r] = [mode, row];
    const got = await trackingApi.seeAllInfo(m, r).catch(() => null);
    if (m === mode && r === row) info = got;
  }

  $effect(() => {
    void [mode, row];
    info = null;
    untrack(() => void loadInfo());
  });

  async function load() {
    if (loading || !more || failed) return;
    const at = run;
    loading = true;
    try {
      const got = await trackingApi.seeAll(mode, row, filters, pages + 1, received);
      if (at !== run) return;
      const seen = new Set(items.map(cardKey));
      const fresh = got.items.filter((c) => !seen.has(cardKey(c)));
      items = [...items, ...fresh];
      pages += 1;
      received += got.received;
      // An add-on that ignores `skip` sends the same page again: that is the end too.
      more = got.more && fresh.length > 0;
    } catch {
      if (at === run) failed = true;
    } finally {
      if (at === run) loading = false;
    }
  }

  function restart() {
    run += 1;
    items = [];
    pages = 0;
    received = 0;
    loading = false;
    more = true;
    failed = false;
  }

  /** The `listKey` the posters belong to (a restored list is not loaded again). */
  let shownKey = '';
  $effect(() => {
    const key = listKey;
    untrack(() => {
      if (key === shownKey) return;
      shownKey = key;
      restart();
      void load();
    });
  });

  function retry() {
    failed = false;
    if (!info) void loadInfo();
    void load();
  }

  /** The next page starts while its place is still 600 px below the window. */
  let sentinel = $state<HTMLElement>();
  $effect(() => {
    void items.length;
    if (!sentinel || !more || failed) return;
    const io = new IntersectionObserver((e) => e.some((x) => x.isIntersecting) && void load(), {
      root: sentinel.closest('main'),
      rootMargin: '600px',
    });
    io.observe(sentinel);
    return () => io.disconnect();
  });

  let bar = $state<HTMLElement>();
  let compact = $state(false);
  $effect(() => {
    if (!bar) return;
    const io = new IntersectionObserver(
      ([e]) => (compact = !e!.isIntersecting && e!.boundingClientRect.top < 120),
      { root: bar.closest('main'), rootMargin: '-52px 0px 0px 0px' },
    );
    io.observe(bar);
    return () => io.disconnect();
  });

  /** What the filters are now: the row's preset until the user touches one. */
  const year = $derived(filters.custom ? filters.year : (info?.year ?? filters.year));
  const season = $derived(filters.custom ? filters.season : (info?.season ?? filters.season));

  type Patch = Partial<
    Record<'sort' | 'kind' | 'year' | 'decade' | 'genre' | 'season' | 'format', string | null>
  >;
  function change(patch: Patch) {
    const next = new SvelteURLSearchParams(page.url.search);
    // Any filter but Sort and Type takes the preset over, so it can be cleared.
    const own = Object.keys(patch).some((k) => k !== 'sort' && k !== 'kind');
    const kept = own ? { year: year ? String(year) : null, season, custom: '1' } : {};
    for (const [k, v] of Object.entries({ ...kept, ...patch })) {
      if (v) next.set(k, v);
      else next.delete(k);
    }
    void goto(`/discover/all?${next}`, { replace: true, reset: false });
  }

  /** Decades read "d1990" in the Year menu, so they never clash with the year 1990. */
  const yearValue = $derived(filters.decade ? `d${filters.decade}` : year ? String(year) : null);
  const yearOptions = $derived([
    ...(info?.decades ?? []).map((d) => ({ id: `d${d}`, label: `${d}s` })),
    ...(info?.years ?? []).map((y) => ({ id: String(y), label: String(y) })),
  ]);
  function pickYear(v: string | null) {
    const decade = v?.startsWith('d') ? v.slice(1) : null;
    const single = decade ? null : v;
    change({
      year: single,
      decade,
      // A season needs a single year.
      ...(single ? {} : { season: null }),
      // Cinemeta's year list has no order of its own.
      ...(v && info?.exclusive ? { genre: null, sort: 'popular' } : {}),
    });
  }
  function pickSeason(v: string | null) {
    // A season needs a year: the current one (the menu starts at next year) unless one is set.
    const current = info?.years[1];
    change({ season: v, ...(v ? { decade: null, year: String(year ?? current) } : {}) });
  }
  function pickSort(v: string) {
    // Top rated is a list of its own in Cinemeta, without years.
    change({ sort: v, ...(v === 'rating' && info?.exclusive ? { year: null, decade: null } : {}) });
  }
  function pickGenre(v: string | null) {
    change({ genre: v, ...(v && info?.exclusive ? { year: null, decade: null } : {}) });
  }
  const clear = () => change({ year: null, decade: null, season: null, format: null, genre: null });

  const sort = $derived(filters.sort ?? info?.sort ?? '');
  const kind = $derived(filters.kind ?? info?.kind ?? '');
  const filtered = $derived(!!(year || filters.decade || season || filters.format || filters.genre));
  /** Rows with a type switch are named by what they show now ("Popular shows"). */
  const title = $derived.by(() => {
    if (!info) return 'See all';
    const s = info.sorts.find((o) => o.id === sort);
    const k = info.kinds.find((o) => o.id === kind);
    return s && k ? `${s.label} ${k.label.toLowerCase()}` : info.title;
  });
  const summary = $derived(
    [
      info?.seasons.find((o) => o.id === season)?.label,
      yearOptions.find((o) => o.id === yearValue)?.label,
      info?.formats.find((o) => o.id === filters.format)?.label,
      info?.genres.find((o) => o.id === filters.genre)?.label,
      info?.source,
    ]
      .filter(Boolean)
      .join(' · '),
  );

  let top = $state<HTMLElement>();
  const toTop = () => top?.closest('main')?.scrollTo({ top: 0, behavior: 'smooth' });

  type Snapshot = {
    key: string;
    items: DiscoverCard[];
    pages: number;
    received: number;
    more: boolean;
    scroll: number;
  };
  /** Coming back from a title keeps the loaded posters and the place in them. */
  export function capture(): Snapshot {
    const scroll = top?.closest('main')?.scrollTop ?? 0;
    return { key: listKey, items, pages, received, more, scroll };
  }
  export function restore(s: Snapshot) {
    if (s.key !== listKey || !s.items.length) return;
    restart();
    shownKey = s.key;
    ({ items, pages, received, more } = s);
    requestAnimationFrame(() => top?.closest('main')?.scrollTo({ top: s.scroll }));
  }
</script>

<div class="compact" aria-hidden="true">
  {#if compact}
    <div class="strip">
      <strong>{title}</strong>
      <span class="t-footnote t-2">{summary}</span>
    </div>
  {/if}
</div>

<div class="see-all" bind:this={top}>
  <a class="crumb" href={fromHome ? '/' : '/discover'}>{fromHome ? 'Home' : 'Discover'} ›</a>
  <header>
    <h1>{title}</h1>
    {#if info}<span class="t-footnote t-2">{info.source}</span>{/if}
  </header>

  <div class="bar" bind:this={bar}>
    {#if info}
      {#if info.sorts.length}
        <div class="segment">
          <Segmented
            label="Sort"
            options={info.sorts.map((o) => ({ value: o.id, label: o.label }))}
            value={sort}
            accent="var(--color-on-primary)"
            onchange={pickSort}
          />
        </div>
      {/if}
      {#if info.kinds.length}
        <div class="segment">
          <Segmented
            label="Type"
            options={info.kinds.map((o) => ({ value: o.id, label: o.label }))}
            value={kind}
            accent="var(--color-on-primary)"
            onchange={(v) => change({ kind: v })}
          />
        </div>
      {/if}
      {#if (info.sorts.length || info.kinds.length) && (yearOptions.length || info.genres.length)}
        <span class="divider" aria-hidden="true"></span>
      {/if}
      {#if yearOptions.length}
        <FilterMenu name="Year" value={yearValue} options={yearOptions} onpick={pickYear} />
      {/if}
      {#if info.seasons.length}
        <FilterMenu name="Season" value={season} options={info.seasons} onpick={pickSeason} />
      {/if}
      {#if info.formats.length}
        <FilterMenu
          name="Format"
          value={filters.format}
          options={info.formats}
          onpick={(v) => change({ format: v })}
        />
      {/if}
      {#if info.genres.length}
        <FilterMenu
          name="Genre"
          value={filters.genre ?? null}
          options={info.genres}
          filterable="Filter genres"
          onpick={pickGenre}
        />
      {/if}
      {#if filtered}<button type="button" class="clear" onclick={clear}>Clear filters</button>{/if}
    {/if}
  </div>
  <div class="rule"></div>

  {#if failed && !items.length}
    <div class="state">
      <EmptyState
        icon="cloud"
        title="Couldn't load {title}"
        message="{info?.source.split(' · ').at(-1) ??
          'The source'} didn't answer. Check your connection and try again."
      >
        {#snippet actions()}<Button variant="primary" onclick={retry}>Retry</Button>{/snippet}
      </EmptyState>
    </div>
  {:else if !items.length && !more && !loading}
    <div class="state">
      <EmptyState
        icon="filter"
        title={filtered ? 'No titles match these filters' : 'Nothing here yet'}
        message={filtered ? 'Try another year or genre.' : 'This list is empty right now.'}
      >
        {#snippet actions()}
          {#if filtered}<Button variant="primary" onclick={clear}>Clear filters</Button>{/if}
        {/snippet}
      </EmptyState>
    </div>
  {:else}
    <div class="grid" use:gridNav aria-busy={loading}>
      {#each items as item (cardKey(item))}<DiscoverPoster {item} width={168} />{/each}
      {#if loading || (!items.length && more)}
        {#each { length: items.length ? 6 : 18 }, i (i)}
          <div class="ghost" aria-hidden="true">
            <Skeleton width="168px" height="252px" />
            <Skeleton width="120px" height="13px" />
            <Skeleton width="80px" height="11px" />
          </div>
        {/each}
      {/if}
    </div>
    {#if failed}
      <div class="foot">
        <span>Couldn't load {title}</span>
        <button type="button" class="pill" onclick={retry}>Retry</button>
      </div>
    {:else if !more && !loading}
      <div class="foot">
        <span>End of the list · {items.length} {items.length === 1 ? 'title' : 'titles'}</span>
        <button type="button" class="pill" onclick={toTop}>Back to top</button>
      </div>
    {/if}
    <div bind:this={sentinel} class="sentinel"></div>
  {/if}
</div>

<style>
  .see-all {
    /* A little less on the right, so six posters fit a 1440 px window as on the board. */
    padding: calc(var(--layout-titlebar) + 14px) calc(var(--page-x) - 8px) 72px var(--page-x);
  }
  .compact {
    position: sticky;
    top: var(--layout-titlebar);
    z-index: 20;
    height: 0;
  }
  .strip {
    display: flex;
    align-items: baseline;
    gap: 12px;
    padding: 10px var(--page-x);
    background: var(--color-bg);
    border-bottom: 1px solid var(--color-separator);
  }
  .strip strong {
    font-size: 17px;
    font-weight: 600;
  }
  .crumb {
    font-size: 13px;
    color: var(--color-text-2);
  }
  header {
    display: flex;
    align-items: baseline;
    gap: 12px;
  }
  h1 {
    margin: 0;
    font-size: 28px;
    font-weight: 700;
  }
  .bar {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 12px;
    min-height: 34px;
    margin-top: 16px;
  }
  .segment {
    --seg-thumb: var(--color-primary);
  }
  .segment :global(button:focus-visible) {
    outline: 2px solid var(--color-focus);
    outline-offset: 1px;
  }
  .divider {
    width: 1px;
    height: 22px;
    background: var(--color-separator);
  }
  .clear {
    padding: 7px 4px;
    border: none;
    background: none;
    color: var(--color-accent-text);
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
  }
  .rule {
    height: 1px;
    margin-top: 16px;
    background: var(--color-separator);
  }
  .state {
    padding-top: 72px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, 168px);
    align-items: start;
    gap: 24px 18px;
    padding-top: 22px;
  }
  .ghost {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .foot {
    display: flex;
    align-items: center;
    gap: 14px;
    padding-top: 36px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .foot::before,
  .foot::after {
    content: '';
    flex: 1;
    height: 1px;
    background: var(--color-separator);
  }
  .pill {
    padding: 6px 14px;
    border: none;
    border-radius: 999px;
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-separator);
    color: var(--color-text);
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
  }
  .sentinel {
    height: 1px;
  }
</style>
