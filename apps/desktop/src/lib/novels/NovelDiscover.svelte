<script lang="ts">
  import { goto } from '$app/navigation';
  import BrowseSources from '$lib/sources/BrowseSources.svelte';
  import { forBrowse } from '$lib/sources/prefs.svelte';
  import { sourceLanguages } from '$lib/sources/languages.svelte';
  import { errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Shelf from '$lib/components/Shelf.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import {
    GUTENBERG_ROUTE,
    type NovelBook,
    type NovelCard,
    type NovelPublication,
    type NovelSource,
  } from './api';
  import { novelHref, openNovel } from './actions';
  import BookCard from './BookCard.svelte';
  import BookSheet from './BookSheet.svelte';
  import { authorLine } from './opds';
  import { novelsApi } from './index';
  import PublicationSheet from './PublicationSheet.svelte';

  /**
   * Discover for Novels: trending light novels (AniList), trending books (Open Library), Project Gutenberg's popular
   * books, then what each installed plugin lists as popular. A book opens its sheet with "Find a copy"; a Gutenberg
   * book opens its page with Add to library, since that is already a copy. Plugin rows need no account.
   */
  type State = 'loading' | 'done' | 'error';
  type BookRow = {
    id: 'anilist' | 'openlibrary';
    title: string;
    books: NovelBook[];
    state: State;
    error?: string;
  };
  type PluginRow = { source: NovelSource; cards: NovelCard[]; state: State };

  let bookRows = $state<BookRow[]>([
    { id: 'anilist', title: 'Trending light novels', books: [], state: 'loading' },
    { id: 'openlibrary', title: 'Trending books', books: [], state: 'loading' },
  ]);
  let gutenberg = $state<{ items: NovelPublication[]; state: State }>({ items: [], state: 'loading' });
  let rows = $state<PluginRow[]>([]);
  let loaded = $state(false);

  let sheetOpen = $state(false);
  let sheetBook = $state<NovelBook | null>(null);
  let pgOpen = $state(false);
  let pgBook = $state<NovelPublication | null>(null);
  let pgLoading = $state(false);
  let pgAdding = $state(false);

  $effect(() => {
    let alive = true;
    bookRows.forEach((row, i) => {
      novelsApi
        .bookDiscover(row.id)
        .then((books) => alive && (bookRows[i] = { ...row, books, state: 'done' }))
        .catch((e) => alive && (bookRows[i] = { ...row, books: [], state: 'error', error: errorText(e) }));
    });
    novelsApi
      .gutenbergList(null, null)
      .then((p) => alive && (gutenberg = { items: p.items.slice(0, 18), state: 'done' }))
      .catch(() => alive && (gutenberg = { items: [], state: 'error' }));
    void (async () => {
      // Hidden sources left out, pinned ones first (Sources › Pin, Hide from Browse).
      const installed = await novelsApi
        .sources()
        .then((s) =>
          forBrowse(
            sourceLanguages
              .group(
                s.installed.map((x) => ({ id: x.sourceId, name: x.name, lang: x.lang, repo: x.site, x })),
              )
              .map((g) => sourceLanguages.open(g).x),
            (x) => x.sourceId,
          ),
        )
        .catch(() => []);
      if (!alive) return;
      rows = installed.map((source) => ({ source, cards: [], state: 'loading' as const }));
      loaded = true;
      installed.forEach((source, i) => {
        novelsApi
          .browse(source.sourceId, 1, false)
          .then((cards) => alive && (rows[i] = { source, cards: cards.slice(0, 18), state: 'done' }))
          .catch(() => alive && (rows[i] = { source, cards: [], state: 'error' }));
      });
    })();
    return () => {
      alive = false;
    };
  });

  const nothing = $derived(
    loaded &&
      !rows.length &&
      gutenberg.state !== 'loading' &&
      !gutenberg.items.length &&
      bookRows.every((r) => r.state !== 'loading' && !r.books.length),
  );

  const bookSub = (b: NovelBook) => [b.authors[0], b.year].filter(Boolean).join(' · ') || undefined;

  function showBook(b: NovelBook) {
    sheetBook = b;
    sheetOpen = true;
  }

  /** The sheet opens at once with what the list knew; the summary and formats come with the book's page. */
  async function showGutenberg(p: NovelPublication) {
    pgBook = p;
    pgOpen = true;
    if (p.summary) return;
    pgLoading = true;
    try {
      const d = await novelsApi.gutenbergDetails(p.id);
      if (pgBook?.id === p.id) pgBook = { ...p, ...d, inLibrary: p.inLibrary || d.inLibrary };
    } catch (e) {
      ui.toast({ title: 'The book’s page didn’t load', detail: errorText(e), tone: 'danger' });
    } finally {
      pgLoading = false;
    }
  }

  async function addGutenberg() {
    const p = pgBook;
    if (!p || pgAdding) return;
    pgAdding = true;
    try {
      const n = await novelsApi.gutenbergAdd(p.id);
      pgBook = { ...p, inLibrary: true, novelId: n.id };
      gutenberg.items = gutenberg.items.map((x) =>
        x.id === p.id ? { ...x, inLibrary: true, novelId: n.id } : x,
      );
      pgOpen = false;
      ui.toast({
        title: `Added ${p.title}`,
        detail: 'Downloaded to your library',
        tone: 'success',
        action: { label: 'Open', run: () => openNovel(n.id) },
      });
    } catch (e) {
      ui.toast({ title: `Couldn't add ${p.title}`, detail: errorText(e), tone: 'danger' });
    } finally {
      pgAdding = false;
    }
  }
</script>

<Page title="Discover" eyebrow="Books" subtitle="Light novels, books and what your sources list">
  <BrowseSources mode="novels" />

  {#if nothing}
    <EmptyState
      icon="discover"
      title="Nothing to discover yet"
      message="Check your connection, or add a plugin repo and install a source to see what's popular."
    >
      {#snippet actions()}
        <Button variant="mode" icon="puzzle" onclick={() => goto('/sources?kind=novels&add=1')}>
          Add a plugin repo
        </Button>
      {/snippet}
    </EmptyState>
  {/if}

  {#each bookRows as r (r.id)}
    {#if r.state === 'loading'}
      {@render skeleton(r.title)}
    {:else if r.books.length}
      <Shelf title={r.title} subtitle={r.id === 'anilist' ? 'From AniList' : 'From Open Library, today'}>
        {#each r.books as b (b.title + (b.openlibrary ?? b.anilist ?? ''))}
          <div class="cell">
            <BookCard
              id={b.title}
              title={b.title}
              coverUrl={b.coverUrl}
              subtitle={bookSub(b)}
              onopen={() => showBook(b)}
            />
          </div>
        {/each}
      </Shelf>
    {:else if r.state === 'error'}
      <p class="rowerr t-footnote t-2"><Icon name="alert" size={14} />{r.title} didn't load: {r.error}</p>
    {/if}
  {/each}

  {#if gutenberg.state === 'loading'}
    {@render skeleton('Popular on Project Gutenberg')}
  {:else if gutenberg.items.length}
    <Shelf
      title="Popular on Project Gutenberg"
      subtitle="Free public-domain books"
      href={GUTENBERG_ROUTE}
      linkLabel="Browse"
    >
      {#each gutenberg.items as p (p.id)}
        <div class="cell">
          <BookCard
            id={p.id}
            title={p.title}
            coverUrl={p.coverUrl}
            subtitle={p.authors.length ? authorLine(p.authors) : undefined}
            inLibrary={p.inLibrary}
            onopen={() => void showGutenberg(p)}
          />
        </div>
      {/each}
    </Shelf>
  {/if}

  {#each rows as r (r.source.sourceId)}
    {#if r.state === 'loading'}
      {@render skeleton(r.source.name)}
    {:else if r.cards.length}
      <Shelf title="Popular on {r.source.name}" href="/sources/novel/{r.source.sourceId}" linkLabel="Browse">
        {#each r.cards as c (c.novelId)}
          <div class="cell">
            <MangaCard
              id={c.novelId}
              kind="novels"
              title={c.title}
              thumbnailUrl={c.coverUrl}
              href={novelHref(c.novelId)}
              inLibrary={c.inLibrary}
            />
          </div>
        {/each}
      </Shelf>
    {/if}
  {/each}
</Page>

{#snippet skeleton(title: string)}
  <section class="sk">
    <h2 class="t-headline">{title}</h2>
    <div class="shelf">
      {#each Array.from({ length: 7 }, (_, k) => k) as k (k)}
        <div class="skc">
          <Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="80%" />
        </div>
      {/each}
    </div>
  </section>
{/snippet}

<BookSheet bind:open={sheetOpen} book={sheetBook} />
<PublicationSheet
  bind:open={pgOpen}
  publication={pgBook}
  loading={pgLoading}
  adding={pgAdding}
  onadd={addGutenberg}
  onopen={(id) => {
    pgOpen = false;
    openNovel(id);
  }}
/>

<style>
  .rowerr {
    display: flex;
    align-items: center;
    gap: 6px;
    margin: 0;
  }
  .cell {
    flex: none;
    width: 150px;
  }
  .sk {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .shelf {
    display: flex;
    gap: 18px;
    overflow: hidden;
  }
  .skc {
    flex: none;
    width: 150px;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
</style>
