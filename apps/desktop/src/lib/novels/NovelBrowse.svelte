<script lang="ts">
  import { page } from '$app/state';
  import { covers } from './covers.svelte';
  import { passCheck } from './challenge';
  import { untrack } from 'svelte';
  import { goto } from '$app/navigation';
  import { api, challengeOf, errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { novelHref } from './actions';
  import type { NovelCard, NovelFilterDef, NovelFilterValues, NovelSource } from './api';
  import { activeCount } from './filters';
  import { novelsApi } from './index';
  import { groupSources } from '$lib/sources/languageGroups';
  import LanguageSwitch from '$lib/sources/LanguageSwitch.svelte';
  import { sourceLanguages } from '$lib/sources/languages.svelte';
  import NovelFilterSheet from './NovelFilterSheet.svelte';
  import NovelSettingsSheet from './NovelSettingsSheet.svelte';

  /**
   * Browse one plugin: Popular and Latest, a search field and (when the plugin has filters) a filter sheet. Pages
   * load as you ask for more; an empty page is the end. A failed plugin shows its message, Retry and Open in web
   * view; a Cloudflare check offers Solve in browser.
   */
  let { sourceId }: { sourceId: string } = $props();

  type Tab = 'popular' | 'latest';
  let source = $state<NovelSource | null>(null);
  let defs = $state<Record<string, NovelFilterDef>>({});
  let tab = $state<Tab>('popular');
  // `?q=` comes from a global search's "See all" for this source.
  const initial = page.url.searchParams.get('q') ?? '';
  let query = $state(initial);
  let submitted = $state(initial);
  let filters = $state<NovelFilterValues>({});
  let filterOpen = $state(false);
  let settingsOpen = $state(false);
  let cards = $state<NovelCard[]>([]);
  let pageNo = $state(1);
  let ended = $state(false);
  let loading = $state(true);
  let more = $state(false);
  let error = $state<{ text: string; challenge: { host: string; url: string } | null } | null>(null);
  let token = 0;

  const searching = $derived(submitted.trim().length > 0);
  const filterCount = $derived(activeCount(filters));

  async function fetchPage(n: number): Promise<NovelCard[]> {
    return searching
      ? novelsApi.search(sourceId, submitted.trim(), n)
      : novelsApi.browse(sourceId, n, tab === 'latest', filters);
  }

  async function reload() {
    const t = ++token;
    loading = true;
    error = null;
    ended = false;
    pageNo = 1;
    try {
      const list = await fetchPage(1);
      if (t !== token) return;
      cards = list;
      ended = list.length === 0;
    } catch (e) {
      if (t !== token) return;
      cards = [];
      error = { text: errorText(e), challenge: challengeOf(e) };
    } finally {
      if (t === token) loading = false;
    }
  }

  async function loadMore() {
    if (more || ended || loading) return;
    const t = token;
    more = true;
    try {
      const list = await fetchPage(pageNo + 1);
      if (t !== token) return;
      const seen = new Set(cards.map((c) => c.novelId));
      const fresh = list.filter((c) => !seen.has(c.novelId));
      pageNo += 1;
      cards = [...cards, ...fresh];
      if (!list.length || !fresh.length) ended = true;
    } catch (e) {
      error = { text: errorText(e), challenge: challengeOf(e) };
    } finally {
      more = false;
    }
  }

  // The same source in its other languages (same repo, same name); opening one remembers the choice for its row.
  let siblings = $state<{ id: string; lang: string }[]>([]);
  const offered = $derived(
    siblings.filter((s) => s.id === sourceId || sourceLanguages.shows(s.lang)).map((s) => s.lang),
  );
  function switchLanguage(lang: string) {
    const other = siblings.find((s) => s.lang === lang);
    if (other) void goto(`/sources/novel/${other.id}`);
  }

  $effect(() => {
    void sourceId;
    void (async () => {
      try {
        const [s, catalog] = await Promise.all([
          novelsApi.sources(),
          novelsApi.catalog(false).catch(() => null),
        ]);
        source = s.installed.find((x) => x.sourceId === sourceId) ?? null;
        const own = groupSources(
          s.installed.map((x) => ({
            id: x.sourceId,
            name: x.name,
            lang: x.lang,
            repo: catalog?.plugins.find((p) => p.pluginId === x.pluginId)?.repository ?? x.site,
          })),
        ).find((g) => g.all.some((x) => x.id === sourceId));
        siblings = own?.all ?? [];
        const lang = own?.all.find((x) => x.id === sourceId)?.lang;
        if (own && lang) untrack(() => sourceLanguages.remember(own.key, lang));
        if (source?.hasFilters) defs = await novelsApi.sourceFilters(sourceId);
      } catch {
        /* the listing below shows the failure */
      }
    })();
  });
  // Reloads when the tab, the submitted search or the filters change.
  $effect(() => {
    void tab;
    void submitted;
    void filters;
    void sourceId;
    untrack(() => void reload());
  });

  async function solve() {
    if (!error?.challenge) return;
    if (await passCheck(error.challenge.url).catch(() => false)) void reload();
  }
  const webView = () => {
    // The address that failed (named in the message) beats the plugin's `site`, which may be a placeholder when the
    // real base URL comes from the source's settings.
    const failed = error?.text.match(/https?:\/\/[^\s)]+/)?.[0];
    const url = error?.challenge?.url ?? failed ?? source?.site;
    if (url) void api.openChallenge(url).then(() => reload());
  };

  // Infinite scroll: more when the sentinel nears the viewport.
  let sentinel = $state<HTMLElement>();
  $effect(() => {
    const el = sentinel;
    if (!el) return;
    const io = new IntersectionObserver((e) => e[0]?.isIntersecting && void loadMore(), {
      rootMargin: '600px',
    });
    io.observe(el);
    return () => io.disconnect();
  });
  void covers.load();
</script>

<Page
  title={source?.name ?? 'Source'}
  eyebrow="Books"
  subtitle={source ? [source.site, source.lang].filter(Boolean).join(' · ') : undefined}
>
  {#snippet titleExtra()}
    {#if source && offered.length > 1}
      <LanguageSwitch name={source.name} current={source.lang} languages={offered} onpick={switchLanguage} />
    {/if}
  {/snippet}
  {#snippet actions()}
    <form
      class="search"
      onsubmit={(e) => {
        e.preventDefault();
        submitted = query;
      }}
    >
      <SearchField bind:value={query} placeholder="Search {source?.name ?? 'this source'}" />
    </form>
    {#if source?.hasFilters}
      <IconButton
        icon="sliders"
        label="Filters"
        active={filterCount > 0}
        badge={filterCount || undefined}
        onclick={() => (filterOpen = true)}
      />
    {/if}
    {#if source?.hasSettings}
      <IconButton icon="settings" label="Settings" onclick={() => (settingsOpen = true)} />
    {/if}
    <IconButton icon="refresh" label="Reload" onclick={() => void reload()} />
    <Button variant="ghost" icon="puzzle" onclick={() => goto('/sources?kind=novels')}>Sources</Button>
  {/snippet}

  <div class="bar">
    {#if searching}
      <span class="t-2">Results for “{submitted.trim()}”</span>
      <Button
        size="sm"
        variant="ghost"
        onclick={() => {
          query = '';
          submitted = '';
        }}
      >
        Clear search
      </Button>
    {:else}
      <Segmented
        label="List"
        accent="var(--mode-accent)"
        options={[
          { value: 'popular', label: 'Popular' },
          { value: 'latest', label: 'Latest' },
        ]}
        bind:value={tab}
      />
    {/if}
  </div>

  {#if loading}
    <div class="grid">
      {#each Array.from({ length: 12 }, (_, i) => i) as i (i)}
        <div class="skc"><Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="70%" /></div>
      {/each}
    </div>
  {:else if error && !cards.length}
    <EmptyState
      icon={error.challenge ? 'shield' : 'alert'}
      title={error.challenge ? 'A check is in the way' : 'This source didn’t load'}
      message={error.text}
    >
      {#snippet actions()}
        <Button variant="mode" onclick={() => void reload()}>Retry</Button>
        {#if error?.challenge}
          <Button variant="secondary" icon="globe" onclick={() => void solve()}>Solve in browser</Button>
        {:else if source?.site}
          <Button variant="secondary" icon="globe" onclick={webView}>Open in web view</Button>
        {/if}
      {/snippet}
    </EmptyState>
  {:else if !cards.length}
    <EmptyState
      icon="search"
      title={searching ? `Nothing found for “${submitted.trim()}”` : 'Nothing here'}
      message={filterCount ? 'Loosen a filter to see more.' : 'Try another list or search.'}
    />
  {:else}
    <div class="grid">
      {#each cards as c (c.novelId)}
        <MangaCard
          id={c.novelId}
          kind="novels"
          title={c.title}
          thumbnailUrl={covers.cover(c.novelId, c.sourceId, c.coverUrl)}
          onvisible={() => covers.visible(c.novelId, c.sourceId)}
          oncoverfail={() => covers.fail(c.novelId, c.sourceId)}
          href={novelHref(c.novelId)}
          inLibrary={c.inLibrary}
        />
      {/each}
    </div>
    {#if error}
      <p class="err" role="alert">
        {error.text}
        <Button size="sm" variant="secondary" onclick={() => ((error = null), void loadMore())}>Retry</Button>
      </p>
    {/if}
    <div bind:this={sentinel} class="end">
      {#if more}
        <Skeleton width="120px" height="14px" />
      {:else if ended}
        <span class="t-3 t-footnote">That’s everything.</span>
      {:else}
        <Button variant="secondary" onclick={() => void loadMore()}>Load more</Button>
      {/if}
    </div>
  {/if}
</Page>

<NovelFilterSheet bind:open={filterOpen} {sourceId} {defs} values={filters} onapply={(v) => (filters = v)} />

{#if source?.hasSettings}
  <NovelSettingsSheet bind:open={settingsOpen} {sourceId} onchanged={() => void reload()} />
{/if}

<style>
  .search {
    width: 280px;
  }
  .bar {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 36px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 26px 22px;
  }
  .skc {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .end {
    display: flex;
    justify-content: center;
    padding: 12px 0 24px;
  }
  .err {
    display: flex;
    align-items: center;
    gap: 10px;
    color: var(--color-danger);
    font-size: 13px;
  }
</style>
