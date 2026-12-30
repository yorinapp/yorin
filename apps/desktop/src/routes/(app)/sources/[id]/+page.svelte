<script lang="ts">
  import { untrack } from 'svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { api, challengeOf, errorText } from '$lib/api';
  import type { BrowsePage, FilterList, MangaCard as Card, SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import { listState, EMPTY_HINT } from '$lib/sources/listState';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import Page from '$lib/components/Page.svelte';
  import ChallengeBanner from '$lib/manga/ChallengeBanner.svelte';
  import FilterSheet from '$lib/manga/FilterSheet.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import SourceSettingsSheet from '$lib/manga/SourceSettingsSheet.svelte';
  import VirtualGrid from '$lib/manga/VirtualGrid.svelte';
  import { changedCount } from '$lib/manga/filters';
  import { langName } from '$lib/manga/format';
  import { mangaHref, sources } from '$lib/manga/stores.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import { healthMonitor } from '$lib/sources/monitor.svelte';
  import { sourcePrefs } from '$lib/sources/prefs.svelte';
  import {
    groupSources,
    visibleSources,
    type LangSource,
    type SourceGroup,
  } from '$lib/sources/languageGroups';
  import { mangaLangSources } from '$lib/sources/mangaSources';
  import LanguageSwitch from '$lib/sources/LanguageSwitch.svelte';
  import { sourceLanguages } from '$lib/sources/languages.svelte';

  /** Browse one source: Popular / Latest / Search (debounced) with the source's own filters, endless grid. */
  type Mode = 'popular' | 'latest' | 'search';
  const sourceId = $derived(page.params.id ?? '');
  let source = $state<SourceInfo | null>(null);
  let mode = $state<Mode>(
    page.url.searchParams.get('q')
      ? 'search'
      : page.url.searchParams.get('list') === 'latest'
        ? 'latest'
        : 'popular',
  );
  // `?q=` comes from a global search's "See all" for this source.
  const initialQuery = page.url.searchParams.get('q') ?? '';
  let query = $state(initialQuery);
  let committed = $state(initialQuery);
  let defaults = $state<FilterList>([]);
  let filters = $state<FilterList>([]);
  let filterOpen = $state(false);
  let settingsOpen = $state(false);
  let searchEl = $state<HTMLInputElement>();

  // The same source in its other languages; opening one remembers the choice for its row.
  let group = $state<SourceGroup<LangSource> | null>(null);
  $effect(() => {
    const id = sourceId;
    group = null;
    void (sources.loaded ? Promise.resolve(sources.list) : sources.load())
      .then(mangaLangSources)
      .then((list) => {
        const found = groupSources(list.filter((s) => !s.source.isLocal)).find((g) =>
          g.all.some((s) => s.id === id),
        );
        if (!found || id !== sourceId) return;
        group = found;
        sourceLanguages.remember(found.key, found.all.find((s) => s.id === id)!.lang);
      });
  });
  const offered = $derived(
    group
      ? [
          ...new Set([
            ...visibleSources(group.all, sourceLanguages.value, sourceLanguages.showEvery).map((s) => s.lang),
            ...(source ? [source.lang] : []),
          ]),
        ]
      : [],
  );
  function switchLanguage(lang: string) {
    const other = group?.all.find((s) => s.lang === lang);
    if (other) void goto(`/sources/${other.id}`);
  }

  // Browsing a source makes it the last one used (Browse › Sources › Last used).
  $effect(() => {
    if (sourceId) sourcePrefs.use(`/sources/${sourceId}`);
  });

  let items = $state<Card[]>([]);
  let pageNo = $state(0);
  let hasNext = $state(true);
  let loading = $state(false);
  let error = $state<unknown>(null);
  let generation = 0;
  let filterVersion = $state(0);

  const active = $derived(changedCount(filters, defaults));
  const challenge = $derived(challengeOf(error));
  const empty = $derived(listState(1, items.length, !!source && !source.isLocal));

  async function openInWebView() {
    if (!source) return;
    if (await api.openChallenge(source.baseUrl).catch(() => false)) {
      reset();
      void more();
    }
  }

  $effect(() => {
    const id = sourceId;
    source = null;
    void (sources.loaded ? Promise.resolve(sources.list) : sources.load()).then((list) => {
      source = list.find((s) => s.id === id) ?? null;
    });
    void api
      .filters(id)
      .then((f) => {
        defaults = f;
        filters = structuredClone(f);
      })
      .catch(() => {
        defaults = [];
        filters = [];
      });
  });

  // Debounced search: typing switches to Search; clearing goes back to the list you were on.
  let before: Mode = 'popular';
  $effect(() => {
    const q = query.trim();
    const t = setTimeout(() => {
      if (q === committed) return;
      if (q && mode !== 'search') before = mode;
      committed = q;
      if (q) mode = 'search';
      else if (mode === 'search' && !active) mode = before;
    }, 380);
    return () => clearTimeout(t);
  });

  function reset() {
    generation++;
    items = [];
    pageNo = 0;
    hasNext = true;
    error = null;
    loading = false;
  }

  async function more() {
    if (loading || !hasNext || error) return;
    loading = true;
    const gen = generation;
    const next = pageNo + 1;
    try {
      let res: BrowsePage;
      if (mode === 'latest') res = await api.latest(sourceId, next);
      else if (mode === 'search')
        res = await api.search(sourceId, next, committed, $state.snapshot(filters) as FilterList);
      else res = await api.popular(sourceId, next);
      healthMonitor.record(sourceId, 'browse');
      if (gen !== generation) return;
      const seen = new Set(items.map((i) => i.id));
      items = [...items, ...res.mangas.filter((m) => !seen.has(m.id))];
      pageNo = next;
      hasNext = res.hasNextPage && res.mangas.length > 0;
    } catch (e) {
      healthMonitor.record(sourceId, 'browse', e);
      if (gen === generation) error = e;
    } finally {
      if (gen === generation) loading = false;
    }
  }

  // Any change of source, list, query or filters starts over.
  $effect(() => {
    void sourceId;
    void mode;
    void committed;
    void filterVersion;
    untrack(() => {
      reset();
      void more();
    });
  });

  $effect(() =>
    keys.push('browse', [
      { combo: 'Mod+F', run: () => searchEl?.focus(), label: 'Search this source' },
      { combo: 'Mod+L', run: () => (filterOpen = true), label: 'Filters' },
    ]),
  );

  function applyFilters(next: unknown[]) {
    filters = next;
    if (mode !== 'search') before = mode;
    mode = 'search';
    filterVersion++;
  }
</script>

<Page
  title={source?.name ?? 'Source'}
  eyebrow={source ? (source.isLocal ? 'Local' : langName(source.lang)) : 'Manga'}
>
  {#snippet titleExtra()}
    {#if source && offered.length > 1}
      <LanguageSwitch name={source.name} current={source.lang} languages={offered} onpick={switchLanguage} />
    {/if}
  {/snippet}
  {#snippet actions()}
    <div class="search">
      <SearchField bind:value={query} bind:el={searchEl} placeholder="Search {source?.name ?? ''}" />
    </div>
    {#if filters.length}
      <IconButton
        icon="filter"
        label="Filters"
        shortcut="Mod+L"
        active={active > 0}
        badge={active || undefined}
        onclick={() => (filterOpen = true)}
      />
    {/if}
    {#if source?.hasSettings}
      <IconButton icon="settings" label="Source settings" onclick={() => (settingsOpen = true)} />
    {/if}
    {#if source && !source.isLocal}
      <IconButton
        icon="external"
        label="Open the site"
        onclick={() => source && void api.openExternal(source.baseUrl)}
      />
    {/if}
  {/snippet}

  <div class="bar">
    {#if source}<SourceIcon src={source.iconUrl} name={source.name} local={source.isLocal} size={28} />{/if}
    <Segmented
      label="List"
      size="sm"
      value={mode === 'search' ? 'search' : mode}
      onchange={(v) => {
        if (v !== 'search') {
          query = '';
          committed = '';
        }
        mode = v;
      }}
      options={[
        { value: 'popular' as Mode, label: 'Popular', icon: 'flame' },
        ...(source?.supportsLatest !== false
          ? [{ value: 'latest' as Mode, label: 'Latest', icon: 'clock' }]
          : []),
        ...(mode === 'search'
          ? [{ value: 'search' as Mode, label: committed ? `“${committed}”` : 'Filtered', icon: 'search' }]
          : []),
      ]}
    />
  </div>

  {#if challenge}
    <ChallengeBanner
      host={challenge.host}
      url={challenge.url}
      onresolved={() => {
        reset();
        void more();
      }}
    />
  {/if}

  {#if items.length}
    <div use:gridNav>
      <VirtualGrid
        {items}
        key={(m) => m.id}
        minWidth={150}
        rowHeight={(w) => w * 1.5 + 50}
        gap={[24, 20]}
        onend={() => void more()}
      >
        {#snippet item(m)}
          <MangaCard
            id={m.id}
            title={m.title}
            thumbnailUrl={m.thumbnailUrl}
            href={mangaHref(m.id)}
            inLibrary={m.inLibrary}
          />
        {/snippet}
      </VirtualGrid>
    </div>
  {/if}

  {#if loading}
    <div class="sk" aria-label="Loading">
      {#each Array.from({ length: items.length ? 6 : 12 }, (_, i) => i) as i (i)}
        <div class="skc">
          <Skeleton ratio="2 / 3" radius="var(--radius-md)" />
          <Skeleton width="80%" />
        </div>
      {/each}
    </div>
  {:else if error && !challenge}
    <EmptyState icon="alert" title="{source?.name ?? 'The source'} didn't answer" message={errorText(error)}>
      {#snippet actions()}
        <Button
          variant="primary"
          icon="retry"
          onclick={() => {
            reset();
            void more();
          }}
        >
          Try again
        </Button>
      {/snippet}
    </EmptyState>
  {:else if !items.length && !error}
    <EmptyState
      icon="search"
      title={mode === 'search' ? 'No results' : 'Nothing here yet'}
      message={source?.isLocal
        ? 'Drop .cbz files or folders on the window to add them to Local.'
        : empty.hint
          ? EMPTY_HINT
          : mode === 'search'
            ? 'Try fewer words, or loosen the filters.'
            : 'This source returned an empty list.'}
    >
      {#snippet actions()}
        {#if empty.actions.includes('retry')}
          <Button
            variant="primary"
            icon="retry"
            onclick={() => {
              reset();
              void more();
            }}
          >
            Try again
          </Button>
        {/if}
        {#if empty.actions.includes('openInWebView')}
          <Button variant="secondary" icon="external" onclick={openInWebView}>Open in WebView</Button>
        {/if}
      {/snippet}
    </EmptyState>
  {:else if !hasNext && items.length > 24}
    <p class="end t-footnote t-3">That's everything from {source?.name ?? 'this source'}.</p>
  {/if}
</Page>

{#if source?.hasSettings}
  <SourceSettingsSheet bind:open={settingsOpen} {sourceId} name={source.name} />
{/if}

<FilterSheet bind:open={filterOpen} {filters} {defaults} onapply={applyFilters} />

<style>
  .search {
    width: 280px;
  }
  .bar {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-top: -10px;
  }
  .sk {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 24px 20px;
  }
  .skc {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .end {
    text-align: center;
    padding: 8px 0 0;
  }
</style>
