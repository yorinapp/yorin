<script lang="ts">
  import { goto } from '$app/navigation';
  import { errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { openNovel } from './actions';
  import type { NovelPublication } from './api';
  import { novelsApi } from './index';
  import PublicationGrid from './PublicationGrid.svelte';
  import PublicationSheet from './PublicationSheet.svelte';

  /**
   * Project Gutenberg, a built-in source: Popular books, search, a book's page and Add to library (its EPUB, with
   * images when there is one). The site's robot policy is kept by the core (one request at a time, two seconds
   * apart), so a page can take a moment; pages already read come back at once.
   */
  let query = $state('');
  let submitted = $state('');
  let items = $state<NovelPublication[]>([]);
  let next = $state<string | null>(null);
  let loading = $state(true);
  let more = $state(false);
  let error = $state<string | null>(null);
  let moreError = $state<string | null>(null);
  let sheetOpen = $state(false);
  let sheetBook = $state<NovelPublication | null>(null);
  let detailsLoading = $state(false);
  let adding = $state(false);
  let token = 0;

  const searching = $derived(submitted.trim().length > 0);

  async function load() {
    const t = ++token;
    loading = true;
    error = null;
    moreError = null;
    try {
      const page = await novelsApi.gutenbergList(searching ? submitted.trim() : null, null);
      if (t !== token) return;
      items = page.items;
      next = page.next;
    } catch (e) {
      if (t !== token) return;
      error = errorText(e);
      items = [];
    } finally {
      if (t === token) loading = false;
    }
  }

  async function loadMore() {
    const cursor = next;
    if (!cursor || more) return;
    more = true;
    moreError = null;
    try {
      const page = await novelsApi.gutenbergList(searching ? submitted.trim() : null, cursor);
      const seen = new Set(items.map((p) => p.id));
      items = [...items, ...page.items.filter((p) => !seen.has(p.id))];
      next = page.next;
    } catch (e) {
      moreError = errorText(e);
    } finally {
      more = false;
    }
  }

  $effect(() => {
    void submitted;
    void load();
  });

  /** The sheet opens at once with what the list knew; the summary and formats come with the book's page. */
  async function show(p: NovelPublication) {
    sheetBook = p;
    sheetOpen = true;
    if (p.summary) return;
    detailsLoading = true;
    try {
      const d = await novelsApi.gutenbergDetails(p.id);
      if (sheetBook?.id === p.id) sheetBook = { ...p, ...d, inLibrary: p.inLibrary || d.inLibrary };
    } catch (e) {
      ui.toast({ title: 'The book’s page didn’t load', detail: errorText(e), tone: 'danger' });
    } finally {
      detailsLoading = false;
    }
  }

  async function add(p: NovelPublication) {
    if (adding) return;
    adding = true;
    try {
      const n = await novelsApi.gutenbergAdd(p.id);
      const listed = items.find((x) => x.id === p.id);
      if (listed) {
        listed.inLibrary = true;
        listed.novelId = n.id;
      }
      if (sheetBook?.id === p.id) sheetBook = { ...sheetBook, inLibrary: true, novelId: n.id };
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

<Page
  title="Project Gutenberg"
  eyebrow="Novels · Built in"
  subtitle="Free public-domain books from gutenberg.org"
>
  {#snippet actions()}
    <form
      class="search"
      onsubmit={(e) => {
        e.preventDefault();
        submitted = query.trim();
      }}
    >
      <SearchField bind:value={query} placeholder="Search Project Gutenberg" />
    </form>
    <IconButton icon="refresh" label="Reload" onclick={() => void load()} />
    <Button variant="ghost" icon="puzzle" onclick={() => goto('/sources?kind=novels')}>Sources</Button>
  {/snippet}

  <div class="bar">
    {#if searching}
      <span class="t-2">Results for “{submitted}”</span>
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
      <span class="t-2">Most downloaded</span>
    {/if}
  </div>

  {#if loading}
    <div class="grid">
      {#each Array.from({ length: 12 }, (_, i) => i) as i (i)}
        <div class="skc"><Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="70%" /></div>
      {/each}
    </div>
  {:else if error && !items.length}
    <EmptyState icon="alert" title="Project Gutenberg didn’t load" message={error}>
      {#snippet actions()}
        <Button variant="mode" onclick={() => void load()}>Try again</Button>
      {/snippet}
    </EmptyState>
  {:else if !items.length}
    <EmptyState
      icon="search"
      title={searching ? `Nothing found for “${submitted}”` : 'Nothing here'}
      message="Try other words, or an author’s name."
    >
      {#snippet actions()}
        {#if searching}
          <Button
            variant="secondary"
            onclick={() => {
              query = '';
              submitted = '';
            }}
          >
            Show popular books
          </Button>
        {/if}
      {/snippet}
    </EmptyState>
  {:else}
    <PublicationGrid {items} onopen={(p) => void show(p)} onadd={(p) => void add(p)} onread={openNovel} />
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
        <span class="t-3 t-footnote">That’s everything.</span>
      {/if}
    </div>
  {/if}
</Page>

<PublicationSheet
  bind:open={sheetOpen}
  publication={sheetBook}
  loading={detailsLoading}
  {adding}
  onadd={() => sheetBook && void add(sheetBook)}
  onopen={(id) => openNovel(id)}
/>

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
