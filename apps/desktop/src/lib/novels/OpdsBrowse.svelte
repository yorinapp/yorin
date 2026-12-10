<script lang="ts">
  import { untrack } from 'svelte';
  import { goto } from '$app/navigation';
  import { errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { openNovel } from './actions';
  import AddOpdsServerSheet from './AddOpdsServerSheet.svelte';
  import type { NovelNavLink, NovelOpdsFeed, NovelOpdsServer, NovelPublication } from './api';
  import { novelsApi } from './index';
  import { isAuthError, isOffline, maskedUrl } from './opds';
  import PublicationGrid from './PublicationGrid.svelte';
  import PublicationSheet from './PublicationSheet.svelte';

  /**
   * One book server's catalog: navigation pages (new, popular, authors, series), acquisition pages with paging,
   * search (when the server offers it) and a sheet for a book with Add to library, which downloads the EPUB (or
   * PDF). Back goes one page up. A server that wants a sign-in, or cannot be reached, says so and offers Edit
   * server; the saved password never shows.
   */
  let { sourceId }: { sourceId: string } = $props();

  interface Step {
    url: string | null;
    search: string | null;
  }

  let server = $state<NovelOpdsServer | null>(null);
  let trail = $state<Step[]>([{ url: null, search: null }]);
  let feed = $state<NovelOpdsFeed | null>(null);
  let items = $state<NovelPublication[]>([]);
  let next = $state<string | null>(null);
  let loading = $state(true);
  let more = $state(false);
  let error = $state<{ text: string; auth: boolean; offline: boolean } | null>(null);
  let moreError = $state<string | null>(null);
  let query = $state('');
  let sheetOpen = $state(false);
  let sheetBook = $state<NovelPublication | null>(null);
  let adding = $state(false);
  let editOpen = $state(false);
  let token = 0;
  // Which catalog page each book came from (`opdsAdd` names the page).
  // eslint-disable-next-line svelte/prefer-svelte-reactivity -- a lookup, never rendered.
  const from = new Map<string, string>();

  const step = $derived(trail[trail.length - 1] as Step);
  const title = $derived(feed?.title && trail.length > 1 ? feed.title : (server?.name ?? 'Book server'));
  const groups = $derived((feed?.groups ?? []).filter((g) => g.navigation.length || g.publications.length));
  const empty = $derived(!!feed && !feed.navigation.length && !items.length && !groups.length);

  async function loadServer() {
    try {
      server = (await novelsApi.opdsServers()).find((s) => s.sourceId === sourceId) ?? null;
    } catch {
      server = null;
    }
  }

  async function load() {
    const t = ++token;
    loading = true;
    error = null;
    moreError = null;
    try {
      const s = step;
      const f = s.search
        ? await novelsApi.opdsSearch(sourceId, s.search)
        : await novelsApi.opdsFeed(sourceId, s.url);
      if (t !== token) return;
      feed = f;
      from.clear();
      for (const p of [...f.publications, ...f.groups.flatMap((g) => g.publications)]) from.set(p.id, f.url);
      items = f.publications;
      next = f.next;
    } catch (e) {
      if (t !== token) return;
      error = { text: errorText(e), auth: isAuthError(e), offline: isOffline(e) };
      feed = null;
      items = [];
    } finally {
      if (t === token) loading = false;
    }
  }

  async function loadMore() {
    const url = next;
    if (!url || more) return;
    more = true;
    moreError = null;
    try {
      const f = await novelsApi.opdsFeed(sourceId, url);
      const seen = new Set(items.map((p) => p.id));
      for (const p of f.publications) from.set(p.id, f.url);
      items = [...items, ...f.publications.filter((p) => !seen.has(p.id))];
      next = f.next;
    } catch (e) {
      moreError = errorText(e);
    } finally {
      more = false;
    }
  }

  // A different server starts over (untracked: the loaders read the trail they reset).
  $effect(() => {
    void sourceId;
    untrack(() => {
      trail = [{ url: null, search: null }];
      query = '';
      server = null;
      void loadServer();
      void load();
    });
  });

  function go(link: { href: string }) {
    trail = [...trail, { url: link.href, search: null }];
    void load();
  }
  function back() {
    if (trail.length < 2) return;
    trail = trail.slice(0, -1);
    query = step.search ?? '';
    void load();
  }
  function submit(e: Event) {
    e.preventDefault();
    const q = query.trim();
    if (!q) {
      if (step.search) back();
      return;
    }
    trail = [...trail, { url: null, search: q }];
    void load();
  }

  function show(p: NovelPublication) {
    sheetBook = p;
    sheetOpen = true;
  }

  async function add(p: NovelPublication) {
    if (adding) return;
    adding = true;
    try {
      const n = await novelsApi.opdsAdd(sourceId, from.get(p.id) ?? feed?.url ?? '', p.id);
      p.inLibrary = true;
      p.novelId = n.id;
      sheetOpen = false;
      ui.toast({
        title: `Added ${p.title}`,
        detail: 'Downloaded to your library',
        tone: 'success',
        action: { label: 'Open', run: () => openNovel(n.id) },
      });
    } catch (e) {
      ui.toast({ title: `Couldn't add ${p.title}`, detail: errorText(e), tone: 'danger' });
    } finally {
      adding = false;
    }
  }

  function saved(s: NovelOpdsServer) {
    if (s.sourceId !== sourceId) void goto(`/novel-server/${s.sourceId}`, { replaceState: true });
    else {
      void loadServer();
      void load();
    }
  }

  // More pages when the end scrolls into view.
  let sentinel = $state<HTMLElement>();
  $effect(() => {
    const el = sentinel;
    if (!el) return;
    const io = new IntersectionObserver((e) => e[0]?.isIntersecting && void loadMore(), {
      rootMargin: '500px',
    });
    io.observe(el);
    return () => io.disconnect();
  });
</script>

{#snippet navList(list: NovelNavLink[])}
  <div class="list">
    {#each list as n (n.href + n.title)}
      <button type="button" class="row" onclick={() => go(n)}>
        <span class="ric"><Icon name="library" size={18} /></span>
        <span class="main">
          <span class="name">{n.title}</span>
          {#if n.summary}<span class="sub">{n.summary}</span>{/if}
        </span>
        <Icon name="forward" size={16} class="chev" />
      </button>
    {/each}
  </div>
{/snippet}

<Page
  title={server?.name ?? 'Book server'}
  eyebrow="Novels · Book server"
  subtitle={server ? maskedUrl(server.url) : undefined}
>
  {#snippet actions()}
    {#if feed?.canSearch || step.search}
      <form class="search" onsubmit={submit}>
        <SearchField bind:value={query} placeholder="Search {server?.name ?? 'this server'}" />
      </form>
    {/if}
    <IconButton icon="refresh" label="Reload" onclick={() => void load()} />
    <IconButton icon="settings" label="Edit server" onclick={() => (editOpen = true)} />
    <Button variant="ghost" icon="puzzle" onclick={() => goto('/sources?kind=novels')}>Sources</Button>
  {/snippet}

  {#if trail.length > 1}
    <div class="bar">
      <Button size="sm" variant="ghost" icon="back" onclick={back}>Back</Button>
      <span class="crumb">{step.search ? `Results for “${step.search}”` : title}</span>
    </div>
  {/if}

  {#if loading}
    <div class="grid">
      {#each Array.from({ length: 10 }, (_, i) => i) as i (i)}
        <div class="skc"><Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="70%" /></div>
      {/each}
    </div>
  {:else if error}
    <EmptyState
      icon={error.auth ? 'lock' : 'alert'}
      title={error.auth
        ? 'This server wants you to sign in'
        : error.offline
          ? 'Can’t reach the server'
          : 'The catalog didn’t load'}
      message={error.auth
        ? 'The username or password is missing or wrong. Edit the server to fix it.'
        : error.text}
    >
      {#snippet actions()}
        <Button variant="mode" icon="settings" onclick={() => (editOpen = true)}>Edit server</Button>
        <Button variant="secondary" onclick={() => void load()}>Try again</Button>
        {#if trail.length > 1}<Button variant="ghost" onclick={back}>Back</Button>{/if}
      {/snippet}
    </EmptyState>
  {:else if feed}
    {#if feed.navigation.length}{@render navList(feed.navigation)}{/if}

    {#each groups as g (g.title + (g.href ?? ''))}
      <section class="group">
        <div class="gh">
          <h2 class="t-title3">{g.title}</h2>
          {#if g.href}
            <Button size="sm" variant="ghost" onclick={() => go({ href: g.href! })}>More</Button>
          {/if}
        </div>
        {#if g.navigation.length}{@render navList(g.navigation)}{/if}
        {#if g.publications.length}
          <PublicationGrid
            items={g.publications}
            onopen={show}
            onadd={(p) => void add(p)}
            onread={openNovel}
          />
        {/if}
      </section>
    {/each}

    {#if items.length}
      <PublicationGrid {items} onopen={show} onadd={(p) => void add(p)} onread={openNovel} />
      {#if moreError}
        <p class="err" role="alert">
          {moreError}
          <Button size="sm" variant="secondary" onclick={() => void loadMore()}>Retry</Button>
        </p>
      {/if}
      <div bind:this={sentinel} class="end">
        {#if more}
          <Skeleton width="120px" height="14px" />
        {:else if next}
          <Button variant="secondary" onclick={() => void loadMore()}>Load more</Button>
        {:else}
          <span class="t-3 t-footnote">That’s everything on this page.</span>
        {/if}
      </div>
    {/if}

    {#if empty}
      <EmptyState
        icon="search"
        title={step.search ? `Nothing found for “${step.search}”` : 'Nothing here'}
        message={step.search
          ? 'Try other words, or browse the catalog.'
          : 'This page of the catalog has no books.'}
      >
        {#snippet actions()}
          {#if trail.length > 1}<Button variant="secondary" onclick={back}>Back</Button>{/if}
        {/snippet}
      </EmptyState>
    {/if}
  {/if}
</Page>

<PublicationSheet
  bind:open={sheetOpen}
  publication={sheetBook}
  {adding}
  onadd={() => sheetBook && void add(sheetBook)}
  onopen={(id) => openNovel(id)}
/>
<AddOpdsServerSheet bind:open={editOpen} {server} onsaved={saved} />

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
  .crumb {
    font-size: 14px;
    font-weight: 600;
    color: var(--color-text-2);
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
  .list {
    display: flex;
    flex-direction: column;
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    overflow: hidden;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 58px;
    padding: 10px 16px;
    border: none;
    border-bottom: 1px solid var(--color-hairline);
    background: none;
    color: inherit;
    text-align: left;
    font: inherit;
    cursor: default;
    transition: background var(--dur-fast);
  }
  .row:last-child {
    border-bottom: none;
  }
  .row:hover {
    background: var(--color-hover);
  }
  .ric {
    display: grid;
    place-items: center;
    width: 34px;
    height: 34px;
    border-radius: 10px;
    background: var(--color-fill);
    color: var(--color-text-2);
    flex: none;
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .name {
    font-weight: 600;
    font-size: 14.5px;
  }
  .sub {
    font-size: 12.5px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .row :global(.chev) {
    color: var(--color-text-3);
    flex: none;
  }
  .group {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .gh {
    display: flex;
    align-items: center;
    justify-content: space-between;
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
