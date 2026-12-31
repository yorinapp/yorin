<script lang="ts">
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { untrack } from 'svelte';
  import { challengeOf, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Chip from '$lib/ds/components/Chip.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import Page from '$lib/components/Page.svelte';
  import Shelf from '$lib/components/Shelf.svelte';
  import ChallengeBanner from '$lib/manga/ChallengeBanner.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { mangaHref } from '$lib/manga/stores.svelte';
  import { orderNovelRows } from '$lib/search/novelRows';
  import HitCard from '$lib/search/HitCard.svelte';
  import SearchHistory from '$lib/search/SearchHistory.svelte';
  import { parseScope, scopeTypes, searchTypes, type SearchSection } from '$lib/search/grouping';
  import { globalSearch, type SourceRow } from '$lib/search/store.svelte';
  import { parsePopular, popularFor, popularKinds, type PopularKind } from '$lib/search/popular';
  import { popular, PopularPager } from '$lib/search/popular.svelte';
  import DiscoverPoster from '$lib/tracking/DiscoverPoster.svelte';
  import { cardHref, interceptOpen } from '$lib/media/open';
  import { modeInfo } from '$lib/nav';
  import { settings } from '$lib/settings/settings.svelte';
  import type { MediaCard as MediaCardT } from '$lib/media/types';
  import type { DiscoverCard } from '$lib/tracking';

  /**
   * Search everything at once, split by type like Stremio: In your library, Movies, TV shows, Anime, Manga —
   * each a row of posters with "See all" (`?type=`). Library matches show at once; every enabled provider and
   * installed manga source answers once typing pauses. Recent searches sit under the empty field, then Popular
   * movies, TV shows and anime (`?popular=` shows one as a paged grid). `?scope=movies|anime|manga` is a section's
   * search: only that section's types, the library included. Without `?scope=` it opens on the section you're in;
   * `scope=all` searches everything.
   */
  type View = 'sources' | 'all' | 'library' | (typeof searchTypes)[number]['id'];
  const views: View[] = ['sources', 'all', 'library', 'movie', 'tv', 'anime', 'manga', 'novel'];

  let query = $state(page.url.searchParams.get('q') ?? globalSearch.query);
  const q = $derived(query.trim());
  // No `?scope=` means the section you're in (Manga, Anime, Movies & TV, Novels); `scope=all` searches everything.
  const scope = $derived(parseScope(page.url.searchParams.get('scope') ?? (settings.value.mode as string)));
  const inScope = $derived(scopeTypes(scope));
  const view = $derived.by((): View => {
    const t = page.url.searchParams.get('type') as View | null;
    if (!t || !views.includes(t)) return 'sources';
    if (t === 'library') return globalSearch.showLibrary ? t : 'sources';
    return t === 'sources' || t === 'all' || inScope[t] ? t : 'sources';
  });
  const popularView = $derived(q ? null : parsePopular(page.url.searchParams.get('popular')));
  const popularShown = $derived(popularFor(scope, settings.value.enabledModes));
  $effect(() => {
    if (!q) void popular.load();
  });
  let pager = $state<PopularPager | null>(null);
  $effect(() => {
    const k = popularView;
    if (!k) {
      pager = null;
      return;
    }
    const p = new PopularPager(k);
    pager = p;
    void p.start();
  });
  let sentinel = $state<HTMLDivElement>();
  $effect(() => {
    const el = sentinel;
    const p = pager;
    if (!el || !p) return;
    const io = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) void p.more();
      },
      { rootMargin: '600px' },
    );
    io.observe(el);
    return () => io.disconnect();
  });
  const scopeLabel = $derived(scope === 'all' ? null : modeInfo(scope).label);

  // A new `?q=` (Discover, a tracker, the palette's "See all") replaces what is typed.
  $effect(() => {
    const fromUrl = page.url.searchParams.get('q');
    if (fromUrl !== null && fromUrl !== untrack(() => query)) query = fromUrl;
  });

  $effect(() => {
    const term = q;
    const sc = scope;
    void globalSearch.searchLibrary(term, sc);
    const t = setTimeout(() => void globalSearch.run(term, { scope: sc }), term ? 500 : 0);
    return () => clearTimeout(t);
  });

  const sections = $derived(globalSearch.sections(view === 'all' ? 20 : Infinity));
  const shown = $derived(
    view === 'all' || view === 'sources' ? sections : sections.filter((s) => s.id === view),
  );
  const counts = $derived(Object.fromEntries(sections.map((s) => [s.id, s.hits.length])));

  function hrefFor(v: View, extra: { popular?: PopularKind; scope?: string } = {}) {
    const sc = extra.scope ?? scope;
    const parts = [
      q && `q=${encodeURIComponent(q)}`,
      v !== 'sources' && `type=${v}`,
      extra.popular && `popular=${extra.popular}`,
      `scope=${sc}`,
    ].filter(Boolean);
    return `/search${parts.length ? `?${parts.join('&')}` : ''}`;
  }
  const popularLabel = (k: PopularKind) => popularKinds.find((x) => x.id === k)!.label;

  function pick(text: string) {
    query = text;
    globalSearch.remember(text);
  }

  const remember = () => q && globalSearch.remember(q);

  // Manga sources still answering or failed, for the Manga view (Cloudflare checks need a click).
  const sourceRows = $derived(
    [...globalSearch.sourceRows.entries()].sort(([ai, a], [bi, b]) => {
      const rank = (r: SourceRow) =>
        r.items.length ? 0 : r.state === 'loading' ? 1 : r.state === 'error' ? 3 : 2;
      return rank(a) - rank(b) || ai - bi;
    }),
  );

  const filterLabel = (v: View) =>
    v === 'sources'
      ? 'By source'
      : v === 'all'
        ? 'By type'
        : v === 'library'
          ? 'In your library'
          : searchTypes.find((t) => t.id === v)!.label;
</script>

<Page title="Search" width="wide">
  <div class="top">
    <div class="field">
      <SearchField
        bind:value={query}
        size="lg"
        placeholder={scope === 'movies'
          ? 'Movies and TV shows — your library and every catalog'
          : scope === 'anime'
            ? 'Anime — your library and every source'
            : scope === 'manga'
              ? 'Manga — your library and every source'
              : scope === 'novels'
                ? 'Books — your library and every installed plugin'
                : 'Movies, shows, anime, manga and books — your library and every source'}
        autofocus
        onkeydown={(e) => {
          if (e.key === 'Enter') {
            remember();
            void globalSearch.run(q, { force: true, scope });
          }
        }}
      />
    </div>
  </div>

  {#if scopeLabel}
    <p class="scope t-2">
      Searching {scopeLabel} only.
      <a href={hrefFor(view, { scope: 'all' })}>Search everything</a>
    </p>
  {/if}

  {#if !q && popularView && pager}
    <div class="popular-head">
      <a class="back" href={hrefFor('sources')}>‹ Search</a>
      <h2 class="t-title2">{popularLabel(popularView)}</h2>
    </div>
    <div class="grid" use:gridNav>
      {#each pager.items as it, i (i)}
        {@render popularItem(it, true)}
      {/each}
    </div>
    {#if pager.loading}{@render loading()}{/if}
    {#if pager.started && !pager.loading && !pager.items.length}
      <EmptyState
        icon="search"
        title="Nothing here yet"
        message="Your catalogs didn't answer. Try again later."
      />
    {/if}
    {#if pager.started && !pager.done}<div class="sentinel" bind:this={sentinel}></div>{/if}
  {:else if !q}
    <SearchHistory onpick={pick} />
    {#each popularShown as k (k)}
      {@const row = popular.rows[k]}
      {#if row?.items.length}
        <Shelf title={popularLabel(k)} href={hrefFor('sources', { popular: k })} linkLabel="Show all">
          {#each row.items as it, i (i)}
            <div class="cell">{@render popularItem(it, false)}</div>
          {/each}
        </Shelf>
      {:else if popular.loading}
        <section class="block">
          <h2 class="t-headline">{popularLabel(k)}</h2>
          {@render loading()}
        </section>
      {/if}
    {/each}
    {#if !popularShown.some((k) => popular.rows[k]?.items.length) && !popular.loading}
      <EmptyState
        icon="search"
        title={scopeLabel ? `Search ${scopeLabel}` : 'Search your library and sources'}
        message={scopeLabel
          ? 'Results come from your library and this section’s sources only.'
          : 'Results come back split by type: movies, TV shows, anime and manga. Your library shows first.'}
      />
    {/if}
  {:else}
    <div class="filters" role="tablist" aria-label="Result type">
      {#each views.filter((v) => v === 'sources' || v === 'all' || v === 'library' || inScope[v]) as v (v)}
        {#if v === 'sources' || v === 'all' || counts[v] || view === v}
          <Chip selected={view === v} onclick={() => goto(hrefFor(v), { replaceState: true })}>
            {filterLabel(v)}
            {#if v !== 'all' && counts[v]}<span class="count">{counts[v]}</span>{/if}
          </Chip>
        {/if}
      {/each}
      {#if globalSearch.searching}<span class="busy t-3">Searching {globalSearch.pending} more…</span>{/if}
      <label class="libtoggle t-2" title="Show titles from your library first">
        Library results
        <Toggle
          label="Show library results"
          checked={globalSearch.showLibrary}
          onchange={(on) => globalSearch.setShowLibrary(on)}
        />
      </label>
    </div>

    <div class="results" onclick={remember} role="presentation">
      {#if view === 'sources'}
        {@render bySource()}
      {:else if view === 'all'}
        {#each shown as s (s.id)}
          {@const own = s.hits.filter((h) => h.type !== 'book')}
          {@const books = s.hits.filter((h) => h.type === 'book')}
          {#if s.id === 'novel'}
            {#if books.length}
              <Shelf title="Books" subtitle={String(books.length)} href={hrefFor(s.id)} linkLabel="Show all">
                {#each books as h (h.key)}
                  <div class="cell"><HitCard hit={h} /></div>
                {/each}
              </Shelf>
            {/if}
            {@render novelSourceRows(true)}
          {:else}
            {#if own.length}
              <Shelf title={s.label} subtitle={String(own.length)} href={hrefFor(s.id)} linkLabel="Show all">
                {#each own as h (h.key)}
                  <div class="cell"><HitCard hit={h} /></div>
                {/each}
              </Shelf>
            {/if}
            {#if books.length}
              <Shelf title="Books" subtitle={String(books.length)} href={hrefFor(s.id)} linkLabel="Show all">
                {#each books as h (h.key)}
                  <div class="cell"><HitCard hit={h} /></div>
                {/each}
              </Shelf>
            {/if}
          {/if}
        {:else}
          {#if globalSearch.searching}
            {@render loading()}
          {:else}
            <EmptyState
              icon="search"
              title="Nothing found"
              message="No library title, source or catalog has “{q}”."
            />
          {/if}
        {/each}
        {#if !shown.some((x) => x.id === 'novel')}{@render novelSourceRows(true)}{/if}
        {#if shown.length && globalSearch.searching}{@render loading()}{/if}
      {:else if view === 'manga'}
        {@render mangaView(shown[0])}
      {:else if view === 'novel' && (shown[0] || globalSearch.novelSources.length)}
        {@const books = (shown[0]?.hits ?? []).filter((h) => h.type === 'book')}
        {#if books.length}
          <h2 class="t-headline books">Books</h2>
          <div class="grid" use:gridNav>
            {#each books as h (h.key)}<HitCard hit={h} />{/each}
          </div>
        {/if}
        {@render novelSourceRows(false)}
      {:else if shown[0]}
        <div class="grid" use:gridNav>
          {#each shown[0].hits as h (h.key)}<HitCard hit={h} />{/each}
        </div>
      {:else if globalSearch.searching}
        {@render loading()}
      {:else}
        <EmptyState
          icon="search"
          title="Nothing found"
          message="No {filterLabel(view).toLowerCase()} match “{q}”."
        />
      {/if}
      {#if globalSearch.mediaFailed.length && view !== 'manga'}
        <p class="t-2 err">
          Skipped: {[...new Set(globalSearch.mediaFailed.map((f) => f.name))].join(', ')} (failed or timed out)
        </p>
      {:else if globalSearch.mediaError && view !== 'manga'}<p class="t-2 err">
          {globalSearch.mediaError}
        </p>{/if}
    </div>
  {/if}
</Page>

{#snippet popularItem(it: MediaCardT | DiscoverCard, wide: boolean)}
  {#if 'provider' in it}
    <div onclickcapture={interceptOpen(it)} role="presentation">
      <MangaCard
        id={`${it.provider}|${it.url}`}
        title={it.title}
        thumbnailUrl={it.thumbnailUrl}
        href={cardHref(it)}
        subtitle={it.caption ?? (it.year ? String(it.year) : undefined)}
        inLibrary={it.inLibrary}
      />
    </div>
  {:else}
    <DiscoverPoster item={it} width={wide ? undefined : 140} />
  {/if}
{/snippet}

{#snippet novelSourceRows(shelves: boolean)}
  {@const rows = orderNovelRows(globalSearch.novelSources)}
  {#each rows.results as r (r.sourceId)}
    {#if shelves}
      <Shelf title={r.name} subtitle={String(r.hits.length)} href={hrefFor('novel')} linkLabel="Show all">
        {#each r.hits as h (h.key)}
          <div class="cell"><HitCard hit={h} /></div>
        {/each}
      </Shelf>
    {:else}
      <h2 class="t-headline books">{r.name}</h2>
      <div class="grid" use:gridNav>
        {#each r.hits as h (h.key)}<HitCard hit={h} />{/each}
      </div>
    {/if}
  {/each}
  {#each rows.checks as r (r.sourceId)}
    <div class="nrow" role="status">
      <strong>{r.name}</strong>
      <span class="t-2">Needs a quick check</span>
      <span class="sp"></span>
      <Button size="sm" variant="secondary" onclick={() => void globalSearch.confirmNovelCheck(r.sourceId)}>
        Confirm in browser
      </Button>
    </div>
  {/each}
  {#each rows.failed as r (r.sourceId)}
    <div class="nrow">
      <strong>{r.name}</strong>
      <span class="t-2 err">Couldn’t search — {r.error}</span>
      <span class="sp"></span>
      <Button size="sm" variant="secondary" onclick={() => void globalSearch.retryNovelSource(r.sourceId)}>
        Retry
      </Button>
    </div>
  {/each}
  {#if rows.empty.length}
    <p class="t-2 nrow">No results in: {rows.empty.map((r) => r.name).join(', ')}</p>
  {/if}
{/snippet}

{#snippet bySource()}
  {@const library = sections.find((s) => s.id === 'library')}
  {@const mediaRows = globalSearch.mediaRows.filter((r) => r.items.length)}
  {@const novelRows = orderNovelRows(globalSearch.novelSources)}
  {#if library?.hits.length}
    <Shelf
      title="In your library"
      subtitle={String(library.hits.length)}
      href={hrefFor('library')}
      linkLabel="See all"
    >
      {#each library.hits as h (h.key)}<div class="cell"><HitCard hit={h} /></div>{/each}
    </Shelf>
  {/if}
  {#each sourceRows as [i, r] (r.source.id)}
    {@const ch = challengeOf(r.error)}
    {#if r.state !== 'done' || r.items.length}
      <section class="block" aria-label={r.source.name}>
        <h2 class="t-headline src">
          <SourceIcon src={r.source.iconUrl} name={r.source.name} size={22} />
          <span>{r.source.name}</span>
          <span class="t-3 n">
            {r.state === 'loading'
              ? 'searching…'
              : r.state === 'error'
                ? ch
                  ? 'needs a check'
                  : 'failed'
                : `Manga${r.items.length >= 24 ? ' · 24+' : ''}`}
          </span>
          <a class="all t-2" href="/sources/{r.source.id}?q={encodeURIComponent(q)}">See all</a>
        </h2>
        {#if r.state === 'loading'}
          {@render loading()}
        {:else if ch}
          <ChallengeBanner host={ch.host} url={ch.url} onresolved={() => globalSearch.retrySource(i)} />
        {:else if r.state === 'error'}
          <p class="t-2 err">
            {errorText(r.error)}
            <Button size="sm" variant="secondary" onclick={() => globalSearch.retrySource(i)}>Retry</Button>
          </p>
        {:else}
          <div class="shelf" use:gridNav>
            {#each r.items as m (m.id)}
              <MangaCard
                id={m.id}
                title={m.title}
                thumbnailUrl={m.thumbnailUrl}
                href={mangaHref(m.id)}
                inLibrary={m.inLibrary}
              />
            {/each}
          </div>
        {/if}
      </section>
    {/if}
  {/each}
  {#each mediaRows as r (r.id)}
    <Shelf title={r.title} subtitle={r.caption ?? String(r.items.length)}>
      {#each r.items as it, i (i)}<div class="cell">{@render popularItem(it, false)}</div>{/each}
    </Shelf>
  {/each}
  {#each novelRows.results as r (r.sourceId)}
    <Shelf
      title={r.name}
      subtitle="Books"
      href="/sources/novel/{r.sourceId}?q={encodeURIComponent(q)}"
      linkLabel="See all"
    >
      {#each r.hits as h (h.key)}<div class="cell"><HitCard hit={h} /></div>{/each}
    </Shelf>
  {/each}
  {#if globalSearch.mediaFailed.length || novelRows.checks.length || novelRows.failed.length}
    <div class="issues">
      {#each globalSearch.mediaFailed as f, i (f.name + i)}
        <p class="nrow"><strong>{f.name}</strong> <span class="t-2 err">Couldn’t search — {f.error}</span></p>
      {/each}
    </div>
  {/if}
  {@render novelProblems(novelRows)}
  {#if globalSearch.searching}
    {@render loading()}
  {:else if !library?.hits.length && !sourceRows.some(([, r]) => r.items.length) && !mediaRows.length && !novelRows.results.length}
    <EmptyState
      icon="search"
      title="Nothing found"
      message="No library title or installed source has “{q}”."
    />
  {:else if sourceRows.length + mediaRows.length + novelRows.results.length === 0}
    <p class="t-2">No sources installed for this section.</p>
  {/if}
{/snippet}

{#snippet novelProblems(rows: ReturnType<typeof orderNovelRows>)}
  {#each rows.checks as r (r.sourceId)}
    <div class="nrow" role="status">
      <strong>{r.name}</strong>
      <span class="t-2">Needs a quick check</span>
      <span class="sp"></span>
      <Button size="sm" variant="secondary" onclick={() => void globalSearch.confirmNovelCheck(r.sourceId)}>
        Confirm in browser
      </Button>
    </div>
  {/each}
  {#each rows.failed as r (r.sourceId)}
    <div class="nrow">
      <strong>{r.name}</strong>
      <span class="t-2 err">Couldn’t search — {r.error}</span>
      <span class="sp"></span>
      <Button size="sm" variant="secondary" onclick={() => void globalSearch.retryNovelSource(r.sourceId)}>
        Retry
      </Button>
    </div>
  {/each}
{/snippet}

{#snippet loading()}
  <div class="shelf">
    {#each Array.from({ length: 7 }, (_, k) => k) as k (k)}
      <div class="skc"><Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="80%" /></div>
    {/each}
  </div>
{/snippet}

{#snippet mangaView(merged: SearchSection | undefined)}
  {#if merged}
    <div class="grid" use:gridNav>
      {#each merged.hits as h (h.key)}<HitCard hit={h} />{/each}
    </div>
  {/if}
  <h2 class="t-headline by">By source</h2>
  {#each sourceRows as [i, r] (r.source.id)}
    {@const ch = challengeOf(r.error)}
    <section class="block">
      <h3 class="t-headline src">
        <SourceIcon src={r.source.iconUrl} name={r.source.name} size={22} />
        <a href="/sources/{r.source.id}">{r.source.name}</a>
        <span class="t-3 n">
          {r.state === 'loading'
            ? 'searching…'
            : r.state === 'error'
              ? ch
                ? 'needs a check'
                : 'failed'
              : r.items.length
                ? `${r.items.length}${r.items.length >= 24 ? '+' : ''}`
                : 'no results'}
        </span>
      </h3>
      {#if r.state === 'loading'}
        {@render loading()}
      {:else if ch}
        <ChallengeBanner host={ch.host} url={ch.url} onresolved={() => globalSearch.retrySource(i)} />
      {:else if r.state === 'error'}
        <p class="t-2 err">{errorText(r.error)}</p>
      {:else if r.items.length}
        <div class="shelf" use:gridNav>
          {#each r.items as m (m.id)}
            <MangaCard
              id={m.id}
              title={m.title}
              thumbnailUrl={m.thumbnailUrl}
              href={mangaHref(m.id)}
              inLibrary={m.inLibrary}
            />
          {/each}
        </div>
      {/if}
    </section>
  {:else}
    <p class="t-2">No manga sources installed.</p>
  {/each}
{/snippet}

<style>
  .top {
    display: flex;
    gap: 16px;
    align-items: center;
  }
  .field {
    flex: 1;
    max-width: 720px;
  }
  .filters {
    display: flex;
    align-items: center;
    gap: 8px;
    flex-wrap: wrap;
  }
  .count {
    font-size: 11.5px;
    font-weight: 600;
    opacity: 0.7;
    margin-left: 2px;
  }
  .busy {
    font-size: 12.5px;
    margin-left: 6px;
  }
  .libtoggle {
    display: inline-flex;
    align-items: center;
    gap: 9px;
    margin-left: auto;
    font-size: 13px;
    --sw-on: var(--color-primary);
  }
  .results {
    display: flex;
    flex-direction: column;
    gap: 36px;
  }
  .cell {
    width: 140px;
  }
  .block {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .by {
    margin-top: 8px;
  }
  .n {
    font-weight: 500;
    font-size: 14px;
    margin-left: 4px;
  }
  .src {
    display: flex;
    align-items: center;
    gap: 9px;
  }
  .all {
    margin-left: auto;
    font-weight: 500;
    color: var(--mode-accent, var(--color-primary));
    text-decoration: none;
  }
  .src a:hover,
  .all:hover {
    text-decoration: underline;
  }
  .books {
    margin: 28px 0 12px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 24px 20px;
  }
  .shelf {
    min-width: 0;
    max-width: 100%;
    display: grid;
    grid-auto-flow: column;
    grid-auto-columns: 140px;
    gap: 18px;
    overflow-x: auto;
    padding: 6px 4px 12px;
    margin: -6px -4px 0;
    scrollbar-width: thin;
  }
  .skc {
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .err {
    font-size: 13.5px;
  }
  .scope {
    margin: -4px 0 0;
    font-size: 13.5px;
  }
  .scope a,
  .back {
    color: var(--color-accent-text);
    font-weight: 600;
  }
  .scope a:hover,
  .back:hover {
    text-decoration: underline;
  }
  .popular-head {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }
  .back {
    font-size: 13px;
  }
  .sentinel {
    height: 1px;
  }
  .nrow {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 44px;
    padding: 6px 0;
  }
  .nrow .sp {
    flex: 1;
  }
  .nrow strong {
    font-weight: 600;
  }
</style>
